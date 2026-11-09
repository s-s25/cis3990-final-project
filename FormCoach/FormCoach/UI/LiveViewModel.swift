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
    @ObservationIgnored private var hasStarted = false

    var isBusy: Bool { recordingState != .idle }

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
                self?.snapshot = snapshot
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
        startCamera()
    }

    func resetCount() {
        pipeline.resetCount()
    }

    /// A set can't continue once the camera is interrupted, so keep what was captured.
    func handleBackgrounded() {
        countdownTask?.cancel()
        if case .countdown = recordingState {
            recordingState = .idle
        }
        if recordingState == .recording {
            stopSet()
        }
    }

    func beginSet() {
        guard recordingState == .idle else { return }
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
    }

    func stopSet() {
        guard recordingState == .recording else { return }
        recordingState = .saving
        let store = store
        pipeline.stopRecording { [weak self, camera] result in
            camera.setRotationLocked(false)
            let message: Result<String, Error> = result.flatMap { outcome in
                Result {
                    let directory = try store.prepareDirectory(setId: outcome.record.setId)
                    try store.save(outcome.record, in: directory)
                    let reps = outcome.record.reps.count
                    return outcome.warning ?? "Saved \(reps) rep\(reps == 1 ? "" : "s")."
                }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.recordingState = .idle
                switch message {
                case .success(let text): self.statusMessage = text
                case .failure(let error): self.errorMessage = "The set couldn't be saved: \(error.localizedDescription)"
                }
            }
        }
    }

    private func startRecording() {
        let setId = UUID().uuidString
        let directory: URL
        do {
            directory = try store.prepareDirectory(setId: setId)
        } catch {
            errorMessage = "Couldn't create the set folder: \(error.localizedDescription)"
            recordingState = .idle
            return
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
            directory: directory
        ))
        recordingState = .recording
    }

    private func applySegmentation() {
        pipeline.configure(segmentationSettings)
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
