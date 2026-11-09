import Foundation

/// A single landmark, encoded as `[x, y, z, visibility, presence]` to keep set files small.
public struct PoseLandmark: Codable, Equatable, Sendable {
    public var x: Float
    public var y: Float
    public var z: Float
    public var visibility: Float
    public var presence: Float

    public init(x: Float, y: Float, z: Float, visibility: Float = 1, presence: Float = 1) {
        self.x = x
        self.y = y
        self.z = z
        self.visibility = visibility
        self.presence = presence
    }

    public init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        x = try container.decode(Float.self)
        y = try container.decode(Float.self)
        z = try container.decode(Float.self)
        visibility = try container.decode(Float.self)
        presence = try container.decode(Float.self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.unkeyedContainer()
        try container.encode(x)
        try container.encode(y)
        try container.encode(z)
        try container.encode(visibility)
        try container.encode(presence)
    }
}

/// One person's landmarks from one camera frame, in MediaPipe's 33-point order.
public struct PoseFrame: Equatable, Sendable {
    public static let landmarkCount = 33

    /// Normalized to the upright image: x and y in 0...1.
    public var landmarks: [PoseLandmark]
    /// Metric 3D coordinates centered on the hips.
    public var world: [PoseLandmark]

    public init(landmarks: [PoseLandmark], world: [PoseLandmark]) {
        self.landmarks = landmarks
        self.world = world
    }
}

/// MediaPipe BlazePose landmark indices used by the app.
public enum Joint: Int, CaseIterable, Sendable {
    case nose = 0
    case leftShoulder = 11, rightShoulder = 12
    case leftElbow = 13, rightElbow = 14
    case leftWrist = 15, rightWrist = 16
    case leftHip = 23, rightHip = 24
    case leftKnee = 25, rightKnee = 26
    case leftAnkle = 27, rightAnkle = 28
    case leftHeel = 29, rightHeel = 30
    case leftFootIndex = 31, rightFootIndex = 32
}

public enum Skeleton {
    /// Limb connections drawn by the overlay.
    public static let bones: [(Joint, Joint)] = [
        (.leftShoulder, .rightShoulder),
        (.leftShoulder, .leftElbow), (.leftElbow, .leftWrist),
        (.rightShoulder, .rightElbow), (.rightElbow, .rightWrist),
        (.leftShoulder, .leftHip), (.rightShoulder, .rightHip),
        (.leftHip, .rightHip),
        (.leftHip, .leftKnee), (.leftKnee, .leftAnkle),
        (.rightHip, .rightKnee), (.rightKnee, .rightAnkle),
        (.leftAnkle, .leftHeel), (.leftHeel, .leftFootIndex),
        (.rightAnkle, .rightHeel), (.rightHeel, .rightFootIndex),
    ]
}
