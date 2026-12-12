@preconcurrency import AVFoundation
import FormCoachCore
import Observation
import OSLog
import UIKit

enum RecordingState: Equatable {
    case idle
    case countdown(Int)
    case recording
    case saving
}

struct SetSetup {
    var participantId = ""
    var intent = SetIntent.correct
    var intendedErrors = Set<FormError>()
    var saveVideo = false
    /// Off by default: cues change how people move, which would skew participant data.
    var coachDuringSet = false

    /// A coach-mode set: coached, with no video. It isn't saved, so it needs no participant code.
    static let coach = SetSetup(intent: .natural, coachDuringSet: true)
}

/// What the screen shows for a moment after a rep.
struct RepFeedback: Equatable {
    var cue: FormError?
    /// Which result the cue came from.
    var source: FeedbackSource

    var text: String { cue?.spokenCue ?? "No errors seen" }
    /// The coach view's wording, which says what went right rather than what wasn't seen.
    var coachText: String { cue?.spokenCue ?? "Good rep" }
}

@Observable
final class LiveViewModel {
    private static let countdownSeconds = 5
    nonisolated private static let logger = Logger(subsystem: "edu.upenn.cis3990.FormCoach", category: "pipeline")

    var snapshot = LiveSnapshot()
    var errorMessage: String?
    var statusMessage: String?
    var recordingState = RecordingState.idle
    var setup = SetSetup()
    /// Cues while not recording, for practice and demos.
    var feedbackEnabled = true
    /// Which result drives the on-screen feedback and the spoken cue. Both always run, and both are saved.
    var feedbackSource = FeedbackSource.rules
    /// Whether each exercise's trained model loaded.
    private(set) var classifierStatus: [Exercise: ClassifierStatus] = [:]
    var repFeedback: RepFeedback?
    /// The end-of-set summary, shown after a coached set.
    var recap: SetRecap?
    /// Set when the joints the exercise needs have been out of view for about a second.
    private(set) var framingHint: FramingMonitor.Problem?
    /// When the current set started recording, for the elapsed time on screen.
    private(set) var recordingStartedAt: Date?

    var exercise = Exercise.squat { didSet { applySegmentation() } }
    var view = CameraView.front { didSet { applySegmentation() } }
    var frontVariant = FrontSignalVariant.displacement { didSet { applySegmentation() } }
    var cameraPosition = CameraPosition.front { didSet { startCamera() } }
    var model = PoseModel.full { didSet { loadModel() } }
    var accelerator = PoseAccelerator.gpu { didSet { loadModel() } }

    let previewLayer: AVCaptureVideoPreviewLayer

    @ObservationIgnored private let pipeline = FramePipeline()
    @ObservationIgnored private let camera: CameraService
    @ObservationIgnored private let store = RecordingStore()
    @ObservationIgnored private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    @ObservationIgnored private var rotationObservations: [NSKeyValueObservation] = []
    @ObservationIgnored private var countdownTask: Task<Void, Never>?
    @ObservationIgnored private var feedbackClearTask: Task<Void, Never>?
    @ObservationIgnored private let coach = SpeechCoach()
    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var recordingDirectory: URL?
    @ObservationIgnored private var framing = FramingMonitor()
    /// The set being counted down to or recorded. Research sets use `setup` from the sheet and are saved. Coach sets
    /// aren't, so reps with no participant code or instruction never mix into the study's data.
    @ObservationIgnored private var activeSet: (setup: SetSetup, isSaved: Bool)?

    var isBusy: Bool { recordingState != .idle }

    /// Whether reps get cues now. The countdown follows the set's choice too, so a participant hears nothing before
    /// an uncoached set.
    var isCoaching: Bool {
        recordingState == .idle ? feedbackEnabled : activeSet?.setup.coachDuringSet ?? false
    }

    /// The source the feedback really comes from: the rules, when the model was chosen but this exercise has none.
    var activeFeedbackSource: FeedbackSource {
        guard feedbackSource == .model, case .ready = classifierStatus[exercise] else { return .rules }
        return .model
    }

    /// Why the chosen model can't give feedback for this exercise, shown where the source is chosen.
    var feedbackSourceNote: String? {
        guard feedbackSource == .model else { return nil }
        switch classifierStatus[exercise] ?? .loading {
        case .ready: return nil
        case .loading: return "The model is still loading, so the rules give feedback."
        case .unavailable(let reason): return "\(reason), so the rules give feedback."
        }
    }

    private var segmentationSettings: SegmentationSettings {
        SegmentationSettings(exercise: exercise, view: view, variant: frontVariant)
    }

    init() {
        camera = CameraService(frameQueue: pipeline.queue)
        previewLayer = AVCaptureVideoPreviewLayer(session: camera.session)
        // Letterboxed rather than cropped, so the screen shows exactly what the model sees.
        previewLayer.videoGravity = .resizeAspect

        camera.onFrame = { [pipeline] buffer, angle in
            pipeline.handleFrame(buffer, rotationAngle: angle)
        }
        pipeline.onSnapshot = { [weak self] snapshot in
            DispatchQueue.main.async {
                self?.update(snapshot)
            }
        }
        pipeline.onRepResult = { [weak self] result in
            DispatchQueue.main.async {
                self?.present(result)
            }
        }
        pipeline.onClassifierStatus = { [weak self] status in
            DispatchQueue.main.async {
                self?.classifierStatus = status
            }
        }
        pipeline.onError = { [weak self] message in
            Self.logger.error("\(message, privacy: .public)")
            DispatchQueue.main.async {
                self?.errorMessage = message
            }
        }
    }

    func onAppear() {
        guard !hasStarted else { return }
        hasStarted = true
        UIApplication.shared.isIdleTimerDisabled = true
        applySegmentation()
        loadModel()
        pipeline.loadClassifiers()
        startCamera()
    }

    func resetCount() {
        pipeline.resetCount()
        coach.reset()
    }

    /// A set can't continue once the camera is interrupted, so keep what was captured.
    func handleBackgrounded() {
        countdownTask?.cancel()
        if case .countdown = recordingState {
            recordingState = .idle
            activeSet = nil
        }
        if recordingState == .recording {
            stopSet()
        }
    }

    /// Starts the countdown to a research set, set up in the sheet and saved.
    func beginSet() {
        beginSet(setup, isSaved: true)
    }

    /// Starts the countdown to a coached set that isn't saved.
    func beginCoachSet() {
        beginSet(.coach, isSaved: false)
    }

    private func beginSet(_ setup: SetSetup, isSaved: Bool) {
        guard recordingState == .idle else { return }
        activeSet = (setup, isSaved)
        recap = nil
        countdownTask = Task { [weak self] in
            for remaining in stride(from: Self.countdownSeconds, to: 0, by: -1) {
                self?.recordingState = .countdown(remaining)
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
            }
            self?.startRecording()
        }
    }

    func cancelCountdown() {
        countdownTask?.cancel()
        recordingState = .idle
        activeSet = nil
    }

    func stopSet() {
        guard recordingState == .recording else { return }
        recordingState = .saving
        let store = store
        let recordingDirectory = recordingDirectory
        let isSaved = activeSet?.isSaved ?? true
        // Only after a coached set: an uncoached participant shouldn't see what the rules found either.
        let showsRecap = activeSet?.setup.coachDuringSet ?? false
        // Lets the save finish if the app is sent to the background, which is one way a set gets stopped.
        let backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Save set")
        pipeline.stopRecording(batteryAtEnd: Self.batteryReading()) { [weak self, camera] result in
            camera.setRotationLocked(false)
            let recap = showsRecap ? (try? result.get()).map { SetRecap(record: $0.record) } : nil
            guard isSaved else {
                DispatchQueue.main.async {
                    UIApplication.shared.endBackgroundTask(backgroundTask)
                    guard let self else { return }
                    self.finishSet(recap: recap)
                    if case .failure(let error) = result {
                        self.errorMessage = error.localizedDescription
                    }
                }
                return
            }
            let message: Result<String, Error> = result.flatMap { outcome in
                Result {
                    let directory = try store.prepareDirectory(setId: outcome.record.setId)
                    try store.save(outcome.record, in: directory)
                    return [outcome.warning, Self.summary(of: outcome.record)].compactMap { $0 }.joined(separator: " ")
                }
            }
            if case .failure = message, let recordingDirectory {
                store.discardIfEmpty(recordingDirectory)
            }
            DispatchQueue.main.async {
                UIApplication.shared.endBackgroundTask(backgroundTask)
                guard let self else { return }
                self.finishSet(recap: recap)
                switch message {
                case .success(let text): self.statusMessage = text
                case .failure(let error): self.errorMessage = "The set couldn't be saved: \(error.localizedDescription)"
                }
            }
        }
    }

    private func finishSet(recap: SetRecap?) {
        recordingState = .idle
        activeSet = nil
        recordingStartedAt = nil
        self.recap = recap
    }

    /// The battery level now, or nil when iOS can't report it, as on the simulator.
    private static func batteryReading() -> SetRecord.BatteryReading? {
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true
        guard device.batteryLevel >= 0 else { return nil }
        let charging = device.batteryState == .charging || device.batteryState == .full
        return SetRecord.BatteryReading(level: Double(device.batteryLevel), charging: charging)
    }

    private func startRecording() {
        guard let active = activeSet else {
            recordingState = .idle
            return
        }
        let setup = active.setup
        let setId = UUID().uuidString
        let directory: URL
        if active.isSaved {
            do {
                directory = try store.prepareDirectory(setId: setId)
            } catch {
                errorMessage = "Couldn't create the set folder: \(error.localizedDescription)"
                recordingState = .idle
                activeSet = nil
                return
            }
            recordingDirectory = directory
        } else {
            // Never written to: the pipeline only uses the folder for video, and coach sets save none.
            directory = FileManager.default.temporaryDirectory
            recordingDirectory = nil
        }

        statusMessage = nil
        camera.setRotationLocked(true)
        pipeline.startRecording(RecordingRequest(
            setId: setId,
            participantId: setup.participantId.trimmingCharacters(in: .whitespacesAndNewlines),
            settings: segmentationSettings,
            intent: setup.intent,
            intendedErrors: setup.intent == .deliberate
                ? FormError.errors(for: exercise).filter(setup.intendedErrors.contains)
                : [],
            camera: cameraPosition.rawValue,
            pose: SetRecord.Pose(
                model: model.rawValue,
                delegate: accelerator.rawValue,
                mediapipeVersion: MediaPipePoseEstimator.libraryVersion
            ),
            device: SetRecord.Device(model: Self.hardwareModel(), os: UIDevice.current.systemVersion),
            appBuild: Self.appBuild(),
            startedAt: Date(),
            saveVideo: setup.saveVideo,
            feedbackEnabled: setup.coachDuringSet,
            feedbackSource: activeFeedbackSource,
            directory: directory,
            batteryAtStart: Self.batteryReading()
        ))
        coach.reset()
        recordingStartedAt = Date()
        recordingState = .recording
    }

    /// Shows and speaks a rep's result, if coaching is on for the current mode.
    private func present(_ result: RepResult) {
        // Nothing while the end-of-set summary covers the screen, which is read in silence.
        guard isCoaching, recap == nil else { return }

        let feedback: RepFeedback
        if activeFeedbackSource == .model, let model = result.model {
            feedback = RepFeedback(cue: model.cue, source: .model)
        } else {
            // A rep where every error was "can't tell" says nothing worth showing.
            guard result.rules.verdicts.values.contains(where: { $0 != .cantTell }) else { return }
            feedback = RepFeedback(cue: result.rules.cue, source: .rules)
        }
        repFeedback = feedback
        if let cue = feedback.cue {
            coach.speak(cue)
        }
        feedbackClearTask?.cancel()
        feedbackClearTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            if Task.isCancelled { return }
            self?.repFeedback = nil
        }
    }

    /// The end-of-set message: rep count, then how often the rules, and the model if one ran, flagged each error.
    nonisolated private static func summary(of record: SetRecord) -> String {
        let reps = record.reps.count
        var lines = ["Saved \(reps) rep\(reps == 1 ? "" : "s")."]
        func flagged(by who: String, _ isFlagged: (FormError) -> Int) -> String {
            let counts = FormError.errors(for: record.exercise).compactMap { error -> String? in
                let count = isFlagged(error)
                return count > 0 ? "\(error.displayName) ×\(count)" : nil
            }
            return counts.isEmpty ? "\(who) flagged no errors." : "\(who) flagged: \(counts.joined(separator: ", "))."
        }
        if !record.assessments.isEmpty {
            lines.append(flagged(by: "Rules") { error in record.assessments.count { $0.verdicts[error] == .present } })
        }
        if let model = record.modelAssessments, !model.isEmpty {
            lines.append(flagged(by: "Model") { error in model.count { $0.errorsFound.contains(error) } })
        }
        return lines.joined(separator: " ")
    }

    private func update(_ snapshot: LiveSnapshot) {
        self.snapshot = snapshot
        let hint = framing.update(snapshot.pose, exercise: exercise, view: view, at: ProcessInfo.processInfo.systemUptime)
        // Assigned only on a change, so the views that read it don't rebuild on every frame.
        if hint != framingHint {
            framingHint = hint
        }
    }

    private func applySegmentation() {
        pipeline.configure(segmentationSettings)
        framing.reset()
        framingHint = nil
    }

    private func loadModel() {
        pipeline.loadEstimator(model: model, accelerator: accelerator)
    }

    private func startCamera() {
        let position = cameraPosition
        errorMessage = nil
        Task {
            do {
                let device = try await camera.start(position: position)
                observeRotation(of: device)
            } catch {
                Self.logger.error("\(error.localizedDescription, privacy: .public)")
                errorMessage = error.localizedDescription
            }
        }
    }

    private func observeRotation(of device: AVCaptureDevice) {
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: previewLayer)
        rotationCoordinator = coordinator
        rotationObservations = [
            coordinator.observe(\.videoRotationAngleForHorizonLevelCapture, options: [.initial, .new]) { [camera] coordinator, _ in
                camera.updateCaptureAngle(coordinator.videoRotationAngleForHorizonLevelCapture)
            },
            coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { [weak self] coordinator, _ in
                guard let self else { return }
                let angle = coordinator.videoRotationAngleForHorizonLevelPreview
                Task { @MainActor in
                    self.applyPreviewAngle(angle)
                }
            },
        ]
    }

    private func applyPreviewAngle(_ angle: CGFloat) {
        if let connection = previewLayer.connection, connection.isVideoRotationAngleSupported(angle) {
            connection.videoRotationAngle = angle
        }
    }

    private static func hardwareModel() -> String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
    }

    private static func appBuild() -> String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }
}

#if DEBUG
extension LiveViewModel {
    /// Puts the screen in a given state without a camera, for previews and the sample screens.
    func showSample(
        state: RecordingState,
        snapshot: LiveSnapshot,
        feedback: RepFeedback? = nil,
        framingHint: FramingMonitor.Problem? = nil,
        elapsedSeconds: TimeInterval? = nil
    ) {
        recordingState = state
        self.snapshot = snapshot
        repFeedback = feedback
        self.framingHint = framingHint
        recordingStartedAt = elapsedSeconds.map { Date().addingTimeInterval(-$0) }
    }
}
#endif
