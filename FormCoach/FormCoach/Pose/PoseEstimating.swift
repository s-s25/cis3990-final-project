import CoreMedia
import FormCoachCore

nonisolated enum PoseModel: String, CaseIterable, Identifiable, Sendable {
    case lite
    case full
    case heavy

    var id: String { rawValue }
    var displayName: String { rawValue.capitalized }
    var resourceName: String { "pose_landmarker_\(rawValue)" }
}

nonisolated enum PoseAccelerator: String, CaseIterable, Identifiable, Sendable {
    case gpu
    case cpu

    var id: String { rawValue }
    var displayName: String { rawValue.uppercased() }
}

nonisolated struct PoseEstimate: Sendable {
    let timestampMs: Int
    /// Nil when no person was found.
    let frame: PoseFrame?
    let errorMessage: String?
}

/// The seam between the pipeline and the pose library.
nonisolated protocol PoseEstimating: AnyObject {
    var onResult: (@Sendable (PoseEstimate) -> Void)? { get set }
    /// Starts detection asynchronously. Timestamps must strictly increase.
    func detect(sampleBuffer: CMSampleBuffer, timestampMs: Int) throws
}
