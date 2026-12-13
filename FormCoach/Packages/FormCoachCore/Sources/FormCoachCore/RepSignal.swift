import Foundation

/// Which measurement drives segmentation for a front-view set; side views always use image-plane joint angles.
public enum FrontSignalVariant: String, Codable, CaseIterable, Sendable, Identifiable {
    case displacement
    case worldAngle

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .displacement: "Displacement"
        case .worldAngle: "3D angle"
        }
    }
}

/// Which way a measurement moves as a rep gets deeper.
public enum SignalDirection: String, Codable, Sendable {
    case decreasing
    case increasing
}

/// Tuning for one exercise and view. `span` is the signal travel from the start position to a full rep.
public struct RepSignalConfig: Codable, Equatable, Sendable {
    public var exercise: Exercise
    public var view: CameraView
    public var variant: FrontSignalVariant
    public var direction: SignalDirection
    public var span: Double
    public var minVisibility: Double

    /// Starting estimates. Spans describe a full-depth rep, and the segmenter counts reps well short of that.
    public static func standard(
        exercise: Exercise,
        view: CameraView,
        variant: FrontSignalVariant = .displacement
    ) -> RepSignalConfig {
        let minVisibility = 0.5
        let usesAngle = view == .side || variant == .worldAngle
        let direction: SignalDirection
        let span: Double
        switch (exercise, usesAngle) {
        // A side-view sit-up follows the torso's rise from the floor, the same angle the partial-range rule reads.
        case (.situp, true) where view == .side: (direction, span) = (.increasing, 65)
        case (.squat, true): (direction, span) = (.decreasing, 80)
        case (.pushup, true): (direction, span) = (.decreasing, 80)
        case (.situp, true): (direction, span) = (.decreasing, 65)
        case (.squat, false): (direction, span) = (.decreasing, 1.1)
        // The shoulder-to-elbow gap closes 0.5 to 0.8 shoulder widths on a full push-up, and about 0.3 on a
        // shallow one that should still count so it can be flagged: 0.6 counts T01's December 12 front sets the
        // same as 0.8, and simulated front push-ups 98.1% instead of 88.2% (December 12, 2026).
        case (.pushup, false): (direction, span) = (.decreasing, 0.6)
        case (.situp, false): (direction, span) = (.increasing, 0.9)
        }
        return RepSignalConfig(
            exercise: exercise,
            view: view,
            variant: view == .side ? .displacement : variant,
            direction: direction,
            span: span,
            minVisibility: minVisibility
        )
    }
}

/// Reduces a pose to the single number that moves through each rep.
public struct RepSignalExtractor: Sendable {
    private enum Side {
        case left
        case right
    }

    /// Margin the other side must win by before switching, so the tracked limb doesn't flicker.
    private static let sideSwitchMargin = 0.15
    /// A side-view push-up only counts while the torso is within this many degrees of horizontal, so getting
    /// down into the plank and standing back up aren't counted. Planks measured under 20 and standing over 70.
    private static let pushupMaxTorsoDegrees = 35.0
    /// A front-view sit-up only counts while a knee is raised above the hips by this much of the torso's length,
    /// as it is with the feet planted, so sitting down and standing up aren't counted. On T01's December 12 sets
    /// the knees sat 0.5 to 1.5 torso lengths above the hips during reps and below them while sitting down.
    private static let situpMinKneeRise = 0.3
    /// Shoulder width over torso length below which a front-view frame with only one side visible is skipped.
    private static let oneSidedMinShoulderToTorso = 0.35

    public let config: RepSignalConfig
    private let imageAspect: Double
    private var side: Side?

    /// - Parameter imageAspect: image width divided by height, which makes normalized coordinates isotropic.
    public init(config: RepSignalConfig, imageAspect: Double) {
        self.config = config
        self.imageAspect = imageAspect
    }

    public mutating func value(for frame: PoseFrame) -> Double? {
        guard frame.landmarks.count >= PoseFrame.landmarkCount else { return nil }
        if config.view == .side {
            return sideAngle(frame)
        }
        switch config.variant {
        case .displacement: return frontDisplacement(frame)
        case .worldAngle: return worldAngle(frame)
        }
    }

    private func imagePoint(_ frame: PoseFrame, _ joint: Joint) -> Point3 {
        frame.imagePoint(joint, aspect: imageAspect)
    }

    private func worldPoint(_ frame: PoseFrame, _ joint: Joint) -> Point3 {
        frame.worldPoint(joint)
    }

    private func isVisible(_ frame: PoseFrame, _ joints: [Joint]) -> Bool {
        frame.isVisible(joints, minVisibility: config.minVisibility)
    }

    private func angleJoints(_ side: Side) -> (Joint, Joint, Joint) {
        switch (config.exercise, side) {
        case (.squat, .left): (.leftHip, .leftKnee, .leftAnkle)
        case (.squat, .right): (.rightHip, .rightKnee, .rightAnkle)
        case (.pushup, .left): (.leftShoulder, .leftElbow, .leftWrist)
        case (.pushup, .right): (.rightShoulder, .rightElbow, .rightWrist)
        case (.situp, .left): (.leftShoulder, .leftHip, .leftKnee)
        case (.situp, .right): (.rightShoulder, .rightHip, .rightKnee)
        }
    }

    private func visibilityScore(_ frame: PoseFrame, side: Side) -> Double {
        let (a, b, c) = angleJoints(side)
        return [a, b, c].reduce(0) { $0 + Double(frame.landmarks[$1.rawValue].visibility) } / 3
    }

    private mutating func sideAngle(_ frame: PoseFrame) -> Double? {
        let left = visibilityScore(frame, side: .left)
        let right = visibilityScore(frame, side: .right)
        switch side {
        case .left where right > left + Self.sideSwitchMargin: side = .right
        case .right where left > right + Self.sideSwitchMargin: side = .left
        case nil: side = left >= right ? .left : .right
        default: break
        }
        guard let side else { return nil }
        let (a, b, c) = angleJoints(side)
        // A sit-up's torso elevation needs only the shoulder and hip; the knee is often hidden at the top.
        guard isVisible(frame, config.exercise == .situp ? [a, b] : [a, b, c]) else { return nil }
        if config.exercise == .pushup, !isInPlank(frame, side) { return nil }
        if config.exercise == .situp { return torsoElevation(frame, side) }
        return Geometry.angle(imagePoint(frame, a), at: imagePoint(frame, b), imagePoint(frame, c))
    }

    /// Degrees the torso rises above the floor: about 0 lying back, near 90 sitting up. Unlike the hip angle, it
    /// doesn't return to its starting value when the person sits up and then stands, so getting up isn't a rep.
    private func torsoElevation(_ frame: PoseFrame, _ side: Side) -> Double {
        let (shoulderJoint, hipJoint): (Joint, Joint) = side == .left ? (.leftShoulder, .leftHip) : (.rightShoulder, .rightHip)
        let shoulder = imagePoint(frame, shoulderJoint)
        let hip = imagePoint(frame, hipJoint)
        return atan2(hip.y - shoulder.y, abs(shoulder.x - hip.x)) * 180 / .pi
    }

    private func hasKneesUp(_ frame: PoseFrame) -> Bool {
        [(Joint.leftShoulder, Joint.leftHip, Joint.leftKnee), (.rightShoulder, .rightHip, .rightKnee)].contains { shoulder, hip, knee in
            guard isVisible(frame, [shoulder, hip, knee]) else { return false }
            let torso = Geometry.distance(imagePoint(frame, shoulder), imagePoint(frame, hip))
            return torso > 1e-4 && (imagePoint(frame, hip).y - imagePoint(frame, knee).y) / torso >= Self.situpMinKneeRise
        }
    }

    private func isInPlank(_ frame: PoseFrame, _ side: Side) -> Bool {
        let (shoulderJoint, hipJoint): (Joint, Joint) = side == .left ? (.leftShoulder, .leftHip) : (.rightShoulder, .rightHip)
        guard isVisible(frame, [shoulderJoint, hipJoint]) else { return false }
        let shoulder = imagePoint(frame, shoulderJoint)
        let hip = imagePoint(frame, hipJoint)
        let degrees = atan2(abs(shoulder.y - hip.y), abs(shoulder.x - hip.x)) * 180 / .pi
        return degrees <= Self.pushupMaxTorsoDegrees
    }

    /// Averages both sides, since a head-on view shows them equally.
    private func worldAngle(_ frame: PoseFrame) -> Double? {
        guard frame.world.count >= PoseFrame.landmarkCount else { return nil }
        let (la, lb, lc) = angleJoints(.left)
        let (ra, rb, rc) = angleJoints(.right)
        guard isVisible(frame, [la, lb, lc, ra, rb, rc]),
              let left = Geometry.angle(worldPoint(frame, la), at: worldPoint(frame, lb), worldPoint(frame, lc)),
              let right = Geometry.angle(worldPoint(frame, ra), at: worldPoint(frame, rb), worldPoint(frame, rc))
        else { return nil }
        return (left + right) / 2
    }

    /// Vertical distance between a moving body part and one that stays put or moves the other way, in shoulder
    /// widths so camera distance cancels out.
    ///
    /// Push-ups use the elbows, not the wrists: with the phone on the floor, the hands are the first thing the floor
    /// hides. On T01's three front push-up sets of December 12, both wrists were visible in 12 to 44% of frames and
    /// both elbows in 87 to 90%. The elbows rise toward shoulder height at the bottom, so the gap still closes on
    /// every rep.
    ///
    /// Each side counts when its two joints are visible, and the visible sides are averaged. Turning the camera
    /// hides the far limb long before it changes vertical distances, so one side is enough.
    private func frontDisplacement(_ frame: PoseFrame) -> Double? {
        let pairs: [(upper: Joint, lower: Joint)]
        switch config.exercise {
        case .squat: pairs = [(.leftHip, .leftAnkle), (.rightHip, .rightAnkle)]
        case .pushup: pairs = [(.leftShoulder, .leftElbow), (.rightShoulder, .rightElbow)]
        case .situp: pairs = [(.leftShoulder, .leftHip), (.rightShoulder, .rightHip)]
        }
        guard isVisible(frame, [.leftShoulder, .rightShoulder]) else { return nil }
        if config.exercise == .situp, !hasKneesUp(frame) { return nil }
        let gaps = pairs.filter { isVisible(frame, [$0.upper, $0.lower]) }
            .map { imagePoint(frame, $0.lower).y - imagePoint(frame, $0.upper).y }
        guard !gaps.isEmpty else { return nil }
        let shoulderWidth = Geometry.distance(imagePoint(frame, .leftShoulder), imagePoint(frame, .rightShoulder))
        guard shoulderWidth > 1e-4 else { return nil }
        if gaps.count == 1, !facesCamera(frame, shoulderWidth: shoulderWidth) { return nil }
        return gaps.reduce(0, +) / Double(gaps.count) / shoulderWidth
    }

    /// Whether the shoulders are wide enough, against the torso's length, for the person to be at least half
    /// facing the camera. Torso length doesn't change as a person turns, but shoulder width does, so someone walking
    /// side-on reads narrow: 0.15 to 0.4 in T01's November setup set, against 0.65 or more on December 12 front
    /// reps and a median of 0.48 on simulated reps filmed 45 degrees off. Only a one-sided frame is checked.
    private func facesCamera(_ frame: PoseFrame, shoulderWidth: Double) -> Bool {
        let hips = [Joint.leftHip, .rightHip].filter { isVisible(frame, [$0]) }.map { imagePoint(frame, $0) }
        guard let first = hips.first else { return false }
        let hip = hips.count == 2 ? Point3.midpoint(first, hips[1]) : first
        let shoulders = Point3.midpoint(imagePoint(frame, .leftShoulder), imagePoint(frame, .rightShoulder))
        let torso = Geometry.distance(shoulders, hip)
        return shoulderWidth >= Self.oneSidedMinShoulderToTorso * torso
    }
}
