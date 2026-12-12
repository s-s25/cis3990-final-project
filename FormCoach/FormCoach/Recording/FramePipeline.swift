@preconcurrency import AVFoundation
import FormCoachCore
import OSLog
import QuartzCore

nonisolated struct LiveSnapshot: Sendable {
    var pose: PoseFrame?
    var rotationAngle = 90.0
    var fps = 0.0
    var inferenceMs = 0.0
    var confidence = 0.0
    var thermal = "nominal"
    var signal: Double?
    var progress = 0.0
    var phase = RepPhase.rest
    var repCount = 0
    /// For the latest rep, from capture of its last frame to the rules' decision.
    var feedbackLatencyMs: Double?
    /// For the latest rep, the trained model's time to compute features and predict.
    var modelLatencyMs: Double?
}

/// The rules' and the trained model's results for one completed rep.
nonisolated struct RepResult: Sendable {
    var rules: RepAssessment
    /// Nil for sit-ups, which have no model, and when the model couldn't run.
    var model: ModelAssessment?
}

nonisolated struct SegmentationSettings: Equatable, Sendable {
    var exercise: Exercise
    var view: CameraView
    var variant: FrontSignalVariant

    var signalConfig: RepSignalConfig {
        .standard(exercise: exercise, view: view, variant: variant)
    }
}

nonisolated struct RecordingRequest: Sendable {
    var setId: String
    var participantId: String
    var settings: SegmentationSettings
    var intent: SetIntent
    var intendedErrors: [FormError]
    var camera: String
    var pose: SetRecord.Pose
    var device: SetRecord.Device
    var appBuild: String
    var startedAt: Date
    var saveVideo: Bool
    var feedbackEnabled: Bool
    /// Which result drives the cues, saved so an analysis knows what the participant heard.
    var feedbackSource: FeedbackSource
    var directory: URL
    /// Read on the main actor when the set starts, since UIDevice can't be read from the pipeline's queue.
    var batteryAtStart: SetRecord.BatteryReading?
}

nonisolated struct RecordingOutcome: Sendable {
    var record: SetRecord
    /// Set when landmarks were saved but the video was not.
    var warning: String?
}

nonisolated enum RecordingError: Error, LocalizedError {
    case noFrames

    var errorDescription: String? {
        "No camera frames arrived during the set, so nothing was saved."
    }
}

/// Connects capture, pose, smoothing, segmentation, and recording.
///
/// All mutable state lives on `queue`, which is also the camera's delivery queue, so none of it needs a lock.
/// Video gets every frame; pose gets a frame only when the previous one has finished.
nonisolated final class FramePipeline: @unchecked Sendable {
    private struct PendingPose {
        let timestampMs: Int
        let sentAt: CFTimeInterval
        let rotationAngle: Double
        let width: Int
        let height: Int
    }

    private struct ActiveRecording {
        let request: RecordingRequest
        var startMs: Int?
        var capture: SetRecord.Capture?
        var writer: VideoWriter?
        var videoWarning: String?
        var framesCaptured = 0
        var frames: [SetRecord.Frame] = []
        var reps: [RepRecord] = []
        var assessments: [RepAssessment] = []
        var modelAssessments: [ModelAssessment] = []
        var inferenceTotalMs = 0.0
        var inferenceCount = 0
        var thermalPeak = ProcessInfo.ThermalState.nominal
        var thermalTimeline: [SetRecord.ThermalChange] = []
        var memoryPeakMB = 0.0
        var memoryTotalMB = 0.0
        var memorySamples = 0
        var lastMemorySampleMs: Int?
    }

    /// Recovers if MediaPipe never answers for a frame, which would otherwise stall pose until relaunch.
    private static let pendingTimeout: CFTimeInterval = 1

    let queue = DispatchQueue(label: "formcoach.pipeline", qos: .userInteractive)
    var onSnapshot: (@Sendable (LiveSnapshot) -> Void)?
    /// Called once per completed rep with the rules' verdicts and the trained model's.
    var onRepResult: (@Sendable (RepResult) -> Void)?
    /// Called once the trained models have loaded, or failed to.
    var onClassifierStatus: (@Sendable ([Exercise: ClassifierStatus]) -> Void)?
    var onError: (@Sendable (String) -> Void)?

    private static let logger = Logger(subsystem: "edu.upenn.cis3990.FormCoach", category: "classifier")

    private var estimator: (any PoseEstimating)?
    private var estimatorGeneration = 0
    private var pending: PendingPose?
    private var lastSentMs = Int.min

    private var settings = SegmentationSettings(exercise: .squat, view: .front, variant: .displacement)
    private var smoother = PoseSmoother()
    private var segmenter: RepSegmenter
    private var extractor: RepSignalExtractor?
    private var rules: FormRules?
    private var extractorAspect = 0.0
    /// Smoothed poses covering the longest allowed rep, for the rules to read when a rep ends.
    private var recentPoses: [PoseSample] = []
    /// Raw poses over the same span, including frames with no pose, for the trained model. It was trained on the
    /// raw landmarks saved in set files, not on smoothed ones.
    private var recentRawFrames: [SetRecord.Frame] = []
    /// Trained models by exercise, once loaded. Sit-ups have none.
    private var classifiers: [Exercise: FormClassifier] = [:]
    private var hasLoggedClassifierFailure = false

    private var snapshot = LiveSnapshot()
    private var lastFrameTime: CFTimeInterval?
    private var active: ActiveRecording?

    init() {
        segmenter = RepSegmenter(config: settings.signalConfig)
    }

    func configure(_ newSettings: SegmentationSettings) {
        queue.async { [self] in
            settings = newSettings
            rebuildSegmentation()
        }
    }

    func resetCount() {
        queue.async { [self] in
            rebuildSegmentation()
        }
    }

    /// Loads the trained models off the pipeline's queue, which the camera also delivers on.
    func loadClassifiers() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let loaded = BundledClassifiers.load()
            self?.queue.async { [weak self] in
                guard let self else { return }
                classifiers = loaded.classifiers
                onClassifierStatus?(loaded.status)
            }
        }
    }

    func loadEstimator(model: PoseModel, accelerator: PoseAccelerator) {
        queue.async { [self] in
            estimatorGeneration += 1
            let generation = estimatorGeneration
            pending = nil
            lastSentMs = Int.min
            do {
                let newEstimator = try MediaPipePoseEstimator(model: model, accelerator: accelerator)
                newEstimator.onResult = { [weak self] estimate in
                    self?.queue.async {
                        self?.handle(estimate, generation: generation)
                    }
                }
                estimator = newEstimator
            } catch {
                estimator = nil
                onError?("Couldn't load the \(model.displayName) model: \(error.localizedDescription)")
            }
        }
    }

    /// Runs on `queue`, delivered by the camera.
    func handleFrame(_ sampleBuffer: CMSampleBuffer, rotationAngle: Double) {
        guard let imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let width = CVPixelBufferGetWidth(imageBuffer)
        let height = CVPixelBufferGetHeight(imageBuffer)
        let timestampMs = Self.milliseconds(CMSampleBufferGetPresentationTimeStamp(sampleBuffer))

        updateFrameRate()
        if active != nil {
            recordVideoFrame(sampleBuffer, timestampMs: timestampMs, rotationAngle: rotationAngle, width: width, height: height)
        }
        submitToPose(sampleBuffer, timestampMs: timestampMs, rotationAngle: rotationAngle, width: width, height: height)
    }

    func startRecording(_ request: RecordingRequest) {
        queue.async { [self] in
            settings = request.settings
            rebuildSegmentation()
            active = ActiveRecording(request: request)
        }
    }

    func stopRecording(
        batteryAtEnd: SetRecord.BatteryReading? = nil,
        completion: @escaping @Sendable (Result<RecordingOutcome, Error>) -> Void
    ) {
        queue.async { [self] in
            guard let finished = active, let capture = finished.capture else {
                active?.writer?.cancel()
                active = nil
                completion(.failure(RecordingError.noFrames))
                return
            }
            active = nil

            let record = makeRecord(from: finished, capture: capture, batteryAtEnd: batteryAtEnd)
            let videoWarning = finished.videoWarning
            guard let writer = finished.writer else {
                completion(.success(RecordingOutcome(record: record, warning: videoWarning)))
                return
            }
            writer.finish { error in
                guard let error else {
                    completion(.success(RecordingOutcome(record: record, warning: videoWarning)))
                    return
                }
                var landmarksOnly = record
                landmarksOnly.hasVideo = false
                let warning = "The video couldn't be saved: \(error.localizedDescription)"
                completion(.success(RecordingOutcome(record: landmarksOnly, warning: warning)))
            }
        }
    }

    // MARK: - Pose

    private func submitToPose(_ sampleBuffer: CMSampleBuffer, timestampMs: Int, rotationAngle: Double, width: Int, height: Int) {
        guard let estimator, timestampMs > lastSentMs else { return }
        let now = CACurrentMediaTime()
        if let pending, now - pending.sentAt < Self.pendingTimeout {
            return
        }
        do {
            pending = PendingPose(timestampMs: timestampMs, sentAt: now, rotationAngle: rotationAngle, width: width, height: height)
            lastSentMs = timestampMs
            try estimator.detect(sampleBuffer: sampleBuffer, timestampMs: timestampMs)
        } catch {
            pending = nil
            onError?("Pose detection failed: \(error.localizedDescription)")
        }
    }

    private func handle(_ estimate: PoseEstimate, generation: Int) {
        guard generation == estimatorGeneration,
              let sent = pending, sent.timestampMs == estimate.timestampMs
        else { return }
        pending = nil

        if let message = estimate.errorMessage {
            onError?("Pose detection failed: \(message)")
        }

        let inferenceMs = (CACurrentMediaTime() - sent.sentAt) * 1000
        snapshot.inferenceMs = snapshot.inferenceMs == 0 ? inferenceMs : snapshot.inferenceMs * 0.9 + inferenceMs * 0.1

        let time = Double(estimate.timestampMs) / 1000
        let smoothed = estimate.frame.map { smoother.smooth($0, at: time) }
        if let smoothed {
            remember(PoseSample(ptsMs: Int64(estimate.timestampMs), pose: smoothed))
        }
        rememberRaw(SetRecord.Frame(
            ptsMs: Int64(estimate.timestampMs),
            landmarks: estimate.frame?.landmarks,
            world: estimate.frame?.world
        ))
        let update = segment(smoothed, timestampMs: estimate.timestampMs, width: sent.width, height: sent.height)
        let assessment = update.completedRep.flatMap(assess)
        let modelAssessment = update.completedRep.flatMap { classify($0, width: sent.width, height: sent.height) }
        record(estimate: estimate, update: update, assessment: assessment, modelAssessment: modelAssessment, inferenceMs: inferenceMs)
        if let assessment {
            snapshot.feedbackLatencyMs = assessment.decisionLatencyMs
            snapshot.modelLatencyMs = modelAssessment?.latencyMs
            onRepResult?(RepResult(rules: assessment, model: modelAssessment))
        }

        snapshot.pose = smoothed
        snapshot.rotationAngle = sent.rotationAngle
        snapshot.confidence = smoothed.map(Self.meanVisibility) ?? 0
        snapshot.thermal = Self.name(ProcessInfo.processInfo.thermalState)
        snapshot.signal = update.signal
        snapshot.progress = update.progress
        snapshot.phase = update.phase
        snapshot.repCount = update.repCount
        onSnapshot?(snapshot)
    }

    // MARK: - Segmentation

    private func rebuildSegmentation() {
        segmenter = RepSegmenter(config: settings.signalConfig)
        extractor = nil
        rules = nil
        extractorAspect = 0
        recentPoses = []
        recentRawFrames = []
        smoother.reset()
        snapshot.feedbackLatencyMs = nil
        snapshot.modelLatencyMs = nil
    }

    private func segment(_ pose: PoseFrame?, timestampMs: Int, width: Int, height: Int) -> SegmenterUpdate {
        let aspect = Double(width) / Double(max(height, 1))
        if extractor == nil || aspect != extractorAspect {
            extractor = RepSignalExtractor(config: settings.signalConfig, imageAspect: aspect)
            rules = FormRules(exercise: settings.exercise, view: settings.view, imageAspect: aspect)
            extractorAspect = aspect
        }
        let signal = pose.flatMap { extractor?.value(for: $0) }
        return segmenter.process(signal: signal, ptsMs: Int64(timestampMs))
    }

    private func remember(_ sample: PoseSample) {
        recentPoses.append(sample)
        let cutoff = sample.ptsMs - Int64((segmenter.thresholds.maxRepSeconds + 1) * 1000)
        if let keep = recentPoses.firstIndex(where: { $0.ptsMs >= cutoff }), keep > 0 {
            recentPoses.removeFirst(keep)
        }
    }

    private func rememberRaw(_ frame: SetRecord.Frame) {
        recentRawFrames.append(frame)
        let cutoff = frame.ptsMs - Int64((segmenter.thresholds.maxRepSeconds + 1) * 1000)
        if let keep = recentRawFrames.firstIndex(where: { $0.ptsMs >= cutoff }), keep > 0 {
            recentRawFrames.removeFirst(keep)
        }
    }

    /// Runs the exercise's trained model on the rep's raw poses. `width` and `height` are the camera frame's, as
    /// saved in a set's capture, since the model's features scale image landmarks to pixels.
    private func classify(_ rep: RepRecord, width: Int, height: Int) -> ModelAssessment? {
        guard let classifier = classifiers[settings.exercise] else { return nil }
        do {
            return try classifier.assess(rep: rep, frames: recentRawFrames, width: width, height: height, view: settings.view)
        } catch {
            // Once is enough: the same failure would repeat on every rep.
            if !hasLoggedClassifierFailure {
                hasLoggedClassifierFailure = true
                Self.logger.fault("\(classifier.name, privacy: .public) failed on a rep: \(error.localizedDescription, privacy: .public)")
            }
            return nil
        }
    }

    private func assess(_ rep: RepRecord) -> RepAssessment? {
        guard let rules else { return nil }
        var assessment = rules.assess(rep: rep, samples: recentPoses)
        // Capture timestamps are on the host clock, so this spans pose inference, queueing, and the rules.
        let nowMs = CMClockGetTime(CMClockGetHostTimeClock()).seconds * 1000
        assessment.decisionLatencyMs = max(0, nowMs - Double(rep.endPtsMs))
        return assessment
    }

    // MARK: - Recording

    private func recordVideoFrame(_ sampleBuffer: CMSampleBuffer, timestampMs: Int, rotationAngle: Double, width: Int, height: Int) {
        guard var recording = active else { return }
        recording.framesCaptured += 1

        if recording.startMs == nil {
            recording.startMs = timestampMs
            recording.capture = SetRecord.Capture(
                camera: recording.request.camera,
                orientation: width < height ? "portrait" : "landscape",
                rotationAngle: rotationAngle,
                width: width,
                height: height,
                fps: Int(CameraService.targetFrameRate)
            )
            if recording.request.saveVideo {
                do {
                    let name = RecordingStore.videoName(setId: recording.request.setId)
                    let url = recording.request.directory.appending(path: name)
                    recording.writer = try VideoWriter(url: url, firstBuffer: sampleBuffer, width: width, height: height)
                } catch {
                    recording.videoWarning = "The video couldn't be saved: \(error.localizedDescription)"
                }
            }
        }
        recording.writer?.append(sampleBuffer)
        active = recording
    }

    private func record(
        estimate: PoseEstimate,
        update: SegmenterUpdate,
        assessment: RepAssessment?,
        modelAssessment: ModelAssessment?,
        inferenceMs: Double
    ) {
        guard var recording = active, let startMs = recording.startMs, estimate.timestampMs >= startMs else { return }
        // Drops the second reference to the frames, so appending doesn't copy the whole array on every frame.
        active = nil

        recording.frames.append(SetRecord.Frame(
            ptsMs: Int64(estimate.timestampMs - startMs),
            landmarks: estimate.frame?.landmarks,
            world: estimate.frame?.world
        ))
        recording.inferenceTotalMs += inferenceMs
        recording.inferenceCount += 1
        let thermalState = ProcessInfo.processInfo.thermalState
        recording.thermalPeak = max(recording.thermalPeak, thermalState)
        if recording.thermalTimeline.last?.state != Self.name(thermalState) {
            recording.thermalTimeline.append(SetRecord.ThermalChange(
                ptsMs: Int64(estimate.timestampMs - startMs),
                state: Self.name(thermalState)
            ))
        }
        if recording.lastMemorySampleMs.map({ estimate.timestampMs - $0 >= 1000 }) ?? true,
           let megabytes = MemoryFootprint.megabytes() {
            recording.lastMemorySampleMs = estimate.timestampMs
            recording.memoryPeakMB = max(recording.memoryPeakMB, megabytes)
            recording.memoryTotalMB += megabytes
            recording.memorySamples += 1
        }

        if var rep = update.completedRep {
            let offset = Int64(startMs)
            rep.startPtsMs = max(0, rep.startPtsMs - offset)
            rep.bottomPtsMs -= offset
            rep.endPtsMs -= offset
            recording.reps.append(rep)
            if let assessment {
                recording.assessments.append(assessment)
            }
            if let modelAssessment {
                recording.modelAssessments.append(modelAssessment)
            }
        }
        active = recording
    }

    private func makeRecord(
        from recording: ActiveRecording,
        capture: SetRecord.Capture,
        batteryAtEnd: SetRecord.BatteryReading?
    ) -> SetRecord {
        let request = recording.request
        let battery = request.batteryAtStart.flatMap { start in
            batteryAtEnd.map { SetRecord.Battery(start: start, end: $0) }
        }
        return SetRecord(
            setId: request.setId,
            participantId: request.participantId,
            exercise: request.settings.exercise,
            view: request.settings.view,
            intent: request.intent,
            intendedErrors: request.intendedErrors,
            capture: capture,
            pose: request.pose,
            device: request.device,
            appBuild: request.appBuild,
            startedAt: request.startedAt,
            hasVideo: recording.writer != nil,
            feedbackEnabled: request.feedbackEnabled,
            frames: recording.frames,
            reps: recording.reps,
            assessments: recording.assessments,
            segmenterConfig: SetRecord.SegmenterConfig(
                signal: segmenter.config,
                thresholds: segmenter.thresholds,
                smoothing: smoother.parameters
            ),
            ruleConfig: rules?.thresholds ?? FormRuleThresholds(),
            runtimeSummary: SetRecord.RuntimeSummary(
                framesCaptured: recording.framesCaptured,
                framesWithPose: recording.frames.count(where: { $0.landmarks != nil }),
                videoFramesDropped: recording.writer?.framesDropped ?? 0,
                meanInferenceMs: recording.inferenceTotalMs / Double(max(recording.inferenceCount, 1)),
                thermalPeak: Self.name(recording.thermalPeak),
                battery: battery,
                thermalTimeline: recording.thermalTimeline,
                memoryPeakMB: recording.memorySamples > 0 ? recording.memoryPeakMB : nil,
                memoryMeanMB: recording.memorySamples > 0 ? recording.memoryTotalMB / Double(recording.memorySamples) : nil
            ),
            // Left out when the exercise has no model, so an empty list means the model ran but no rep was counted.
            modelAssessments: classifiers[request.settings.exercise] != nil || !recording.modelAssessments.isEmpty
                ? recording.modelAssessments : nil,
            feedbackSource: request.feedbackSource
        )
    }

    // MARK: - Helpers

    private func updateFrameRate() {
        let now = CACurrentMediaTime()
        if let last = lastFrameTime, now > last {
            let instant = 1 / (now - last)
            snapshot.fps = snapshot.fps == 0 ? instant : snapshot.fps * 0.9 + instant * 0.1
        }
        lastFrameTime = now
    }

    private static func milliseconds(_ time: CMTime) -> Int {
        Int((time.seconds * 1000).rounded())
    }

    private static func meanVisibility(_ pose: PoseFrame) -> Double {
        let joints = Joint.allCases
        return joints.reduce(0) { $0 + Double(pose.landmarks[$1.rawValue].visibility) } / Double(joints.count)
    }

    private static func name(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        @unknown default: "unknown"
        }
    }
}

/// The app's physical memory footprint: the figure Xcode's memory gauge shows and iOS uses to end apps that use too much.
nonisolated enum MemoryFootprint {
    static func megabytes() -> Double? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return Double(info.phys_footprint) / 1_048_576
    }
}

nonisolated extension ProcessInfo.ThermalState: @retroactive Comparable {
    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}
