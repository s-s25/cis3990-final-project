@preconcurrency import AVFoundation
import UIKit

nonisolated enum CameraPosition: String, CaseIterable, Identifiable, Sendable {
    case front
    case back

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .front: "Selfie"
        case .back: "Rear"
        }
    }

    var avPosition: AVCaptureDevice.Position {
        switch self {
        case .front: .front
        case .back: .back
        }
    }
}

nonisolated enum CameraError: Error, LocalizedError {
    case notAuthorized
    case deviceUnavailable
    case configurationFailed

    var errorDescription: String? {
        switch self {
        case .notAuthorized: "Camera access is off. Enable it in Settings > FormCoach."
        case .deviceUnavailable: "No camera is available on this device."
        case .configurationFailed: "The camera could not be configured."
        }
    }
}

/// Owns the capture session and delivers upright BGRA frames on `frameQueue`.
///
/// Rotation is applied on the output connection so MediaPipe, the video file, and the JSON all share one
/// upright coordinate space. Data-output buffers stay unmirrored, keeping left and right anatomical.
nonisolated final class CameraService: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    static let targetFrameRate: Int32 = 30

    let session = AVCaptureSession()
    let frameQueue: DispatchQueue
    /// Called on `frameQueue`. The Double is the rotation applied to that buffer.
    var onFrame: ((CMSampleBuffer, Double) -> Void)?

    private let sessionQueue = DispatchQueue(label: "formcoach.camera.session")
    private let output = AVCaptureVideoDataOutput()
    private var input: AVCaptureDeviceInput?
    private var isConfigured = false
    private var isRotationLocked = false
    private var latestCaptureAngle: CGFloat = 90

    init(frameQueue: DispatchQueue) {
        self.frameQueue = frameQueue
        super.init()
    }

    static func requestAccess() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .video)
    }

    /// Selects the camera, configuring the session the first time, then starts it.
    func start(position: CameraPosition) async throws -> AVCaptureDevice {
        guard await Self.requestAccess() else { throw CameraError.notAuthorized }
        return try await withCheckedThrowingContinuation { continuation in
            sessionQueue.async { [self] in
                do {
                    let device = try configure(position: position)
                    if !session.isRunning {
                        session.startRunning()
                    }
                    continuation.resume(returning: device)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func stop() {
        sessionQueue.async { [self] in
            if session.isRunning {
                session.stopRunning()
            }
        }
    }

    /// Holds the capture rotation still for the length of a set; a recorded video can't change shape.
    func setRotationLocked(_ locked: Bool) {
        sessionQueue.async { [self] in
            isRotationLocked = locked
            if !locked {
                applyCaptureAngle(latestCaptureAngle)
            }
        }
    }

    func updateCaptureAngle(_ angle: CGFloat) {
        sessionQueue.async { [self] in
            latestCaptureAngle = angle
            if !isRotationLocked {
                applyCaptureAngle(angle)
            }
        }
    }

    private func applyCaptureAngle(_ angle: CGFloat) {
        guard let connection = output.connection(with: .video),
              connection.isVideoRotationAngleSupported(angle)
        else { return }
        connection.videoRotationAngle = angle
    }

    private func configure(position: CameraPosition) throws -> AVCaptureDevice {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position.avPosition) else {
            throw CameraError.deviceUnavailable
        }

        session.beginConfiguration()
        defer { session.commitConfiguration() }

        if session.canSetSessionPreset(.hd1280x720) {
            session.sessionPreset = .hd1280x720
        }

        if let input {
            session.removeInput(input)
            self.input = nil
        }
        let newInput = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(newInput) else { throw CameraError.configurationFailed }
        session.addInput(newInput)
        input = newInput

        if !isConfigured {
            output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(self, queue: frameQueue)
            guard session.canAddOutput(output) else { throw CameraError.configurationFailed }
            session.addOutput(output)
            isConfigured = true
        }

        try device.lockForConfiguration()
        let duration = CMTime(value: 1, timescale: Self.targetFrameRate)
        device.activeVideoMinFrameDuration = duration
        device.activeVideoMaxFrameDuration = duration
        device.unlockForConfiguration()

        // A new input resets the connection, including its rotation.
        applyCaptureAngle(latestCaptureAngle)
        return device
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        onFrame?(sampleBuffer, Double(connection.videoRotationAngle))
    }
}

/// Maps a landmark in the upright buffer to the sensor-native space that the preview layer can convert from.
nonisolated enum CaptureGeometry {
    static func devicePoint(uprightX x: CGFloat, y: CGFloat, rotationAngle: Double) -> CGPoint {
        switch Int(rotationAngle.rounded()) {
        case 90: CGPoint(x: y, y: 1 - x)
        case 180: CGPoint(x: 1 - x, y: 1 - y)
        case 270: CGPoint(x: 1 - y, y: x)
        default: CGPoint(x: x, y: y)
        }
    }
}
