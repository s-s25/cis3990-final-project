import CoreMedia
import FormCoachCore
import Foundation
import MediaPipeTasksVision

nonisolated enum PoseEstimatorError: Error, LocalizedError {
    case modelMissing(String)

    var errorDescription: String? {
        switch self {
        case .modelMissing(let name): "The model file \(name).task is missing from the app."
        }
    }
}

nonisolated final class MediaPipePoseEstimator: NSObject, PoseEstimating, PoseLandmarkerLiveStreamDelegate, @unchecked Sendable {
    static let libraryVersion = "1.2.2"

    var onResult: (@Sendable (PoseEstimate) -> Void)?
    private var landmarker: PoseLandmarker?

    init(model: PoseModel, accelerator: PoseAccelerator) throws {
        super.init()
        guard let path = Bundle.main.path(forResource: model.resourceName, ofType: "task") else {
            throw PoseEstimatorError.modelMissing(model.resourceName)
        }
        let options = PoseLandmarkerOptions()
        options.baseOptions.modelAssetPath = path
        options.baseOptions.delegate = accelerator == .gpu ? .GPU : .CPU
        options.runningMode = .liveStream
        options.numPoses = 1
        options.poseLandmarkerLiveStreamDelegate = self
        landmarker = try PoseLandmarker(options: options)
    }

    func detect(sampleBuffer: CMSampleBuffer, timestampMs: Int) throws {
        // Buffers arrive already rotated upright, so the orientation is always `.up`.
        let image = try MPImage(sampleBuffer: sampleBuffer, orientation: .up)
        try landmarker?.detectAsync(image: image, timestampInMilliseconds: timestampMs)
    }

    func poseLandmarker(
        _ poseLandmarker: PoseLandmarker,
        didFinishDetection result: PoseLandmarkerResult?,
        timestampInMilliseconds: Int,
        error: Error?
    ) {
        var frame: PoseFrame?
        if let image = result?.landmarks.first, let world = result?.worldLandmarks.first {
            frame = PoseFrame(
                landmarks: image.map { Self.convert($0.x, $0.y, $0.z, $0.visibility, $0.presence) },
                world: world.map { Self.convert($0.x, $0.y, $0.z, $0.visibility, $0.presence) }
            )
        }
        onResult?(PoseEstimate(timestampMs: timestampInMilliseconds, frame: frame, errorMessage: error?.localizedDescription))
    }

    private static func convert(_ x: Float, _ y: Float, _ z: Float, _ visibility: NSNumber?, _ presence: NSNumber?) -> PoseLandmark {
        PoseLandmark(x: x, y: y, z: z, visibility: visibility?.floatValue ?? 0, presence: presence?.floatValue ?? 0)
    }
}
