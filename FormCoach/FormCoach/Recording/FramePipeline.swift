@preconcurrency import AVFoundation
import FormCoachCore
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
    var directory: URL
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
        var inferenceTotalMs = 0.0
        var inferenceCount = 0
        var thermalPeak = ProcessInfo.ThermalState.nominal
    }

    /// Recovers if MediaPipe never answers for a frame, which would otherwise stall pose until relaunch.
    private static let pendingTimeout: CFTimeInterval = 1

    let queue = DispatchQueue(label: "formcoach.pipeline", qos: .userInteractive)
    var onSnapshot: (@Sendable (LiveSnapshot) -> Void)?
    var onError: (@Sendable (String) -> Void)?

    private var estimator: (any PoseEstimating)?
    private var estimatorGeneration = 0
    private var pending: PendingPose?
    private var lastSentMs = Int.min

    private var settings = SegmentationSettings(exercise: .squat, view: .front, variant: .displacement)
    private var smoother = PoseSmoother()
    private var segmenter: RepSegmenter
    private var extractor: RepSignalExtractor?
    private var extractorAspect = 0.0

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

    func stopRecording(completion: @escaping @Sendable (Result<RecordingOutcome, Error>) -> Void) {
        queue.async { [self] in
            guard let finished = active, let capture = finished.capture else {
                active?.writer?.cancel()
                active = nil
                completion(.failure(RecordingError.noFrames))
                return
            }
            active = nil

            let record = makeRecord(from: finished, capture: capture)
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
        let update = segment(smoothed, timestampMs: estimate.timestampMs, width: sent.width, height: sent.height)
        record(estimate: estimate, update: update, inferenceMs: inferenceMs)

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
        extractorAspect = 0
        smoother.reset()
    }

    private func segment(_ pose: PoseFrame?, timestampMs: Int, width: Int, height: Int) -> SegmenterUpdate {
        let aspect = Double(width) / Double(max(height, 1))
        if extractor == nil || aspect != extractorAspect {
            extractor = RepSignalExtractor(config: settings.signalConfig, imageAspect: aspect)
            extractorAspect = aspect
        }
        let signal = pose.flatMap { extractor?.value(for: $0) }
        return segmenter.process(signal: signal, ptsMs: Int64(timestampMs))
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

    private func record(estimate: PoseEstimate, update: SegmenterUpdate, inferenceMs: Double) {
        guard var recording = active, let startMs = recording.startMs, estimate.timestampMs >= startMs else { return }

        recording.frames.append(SetRecord.Frame(
            ptsMs: Int64(estimate.timestampMs - startMs),
            landmarks: estimate.frame?.landmarks,
            world: estimate.frame?.world
        ))
        recording.inferenceTotalMs += inferenceMs
        recording.inferenceCount += 1
        recording.thermalPeak = max(recording.thermalPeak, ProcessInfo.processInfo.thermalState)

        if var rep = update.completedRep {
            let offset = Int64(startMs)
            rep.startPtsMs = max(0, rep.startPtsMs - offset)
            rep.bottomPtsMs -= offset
            rep.endPtsMs -= offset
            recording.reps.append(rep)
        }
        active = recording
    }

    private func makeRecord(from recording: ActiveRecording, capture: SetRecord.Capture) -> SetRecord {
        let request = recording.request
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
            frames: recording.frames,
            reps: recording.reps,
            segmenterConfig: SetRecord.SegmenterConfig(
                signal: segmenter.config,
                thresholds: segmenter.thresholds,
                smoothing: smoother.parameters
            ),
            runtimeSummary: SetRecord.RuntimeSummary(
                framesCaptured: recording.framesCaptured,
                framesWithPose: recording.frames.count(where: { $0.landmarks != nil }),
                videoFramesDropped: recording.writer?.framesDropped ?? 0,
                meanInferenceMs: recording.inferenceTotalMs / Double(max(recording.inferenceCount, 1)),
                thermalPeak: Self.name(recording.thermalPeak)
            )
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

nonisolated extension ProcessInfo.ThermalState: @retroactive Comparable {
    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}
