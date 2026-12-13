import Foundation

/// A rule's answer for one error on one rep. The raw values match the labels in `docs/labeling-guide.md`.
public enum ErrorVerdict: String, Codable, Sendable {
    case present
    case absent
    /// The view can't show this error, or the joints it needs weren't tracked through enough of the rep.
    case cantTell = "cant_tell"
}

/// Lets error IDs be JSON object keys.
extension FormError: CodingKeyRepresentable {}

/// The rule baseline's result for one rep.
public struct RepAssessment: Codable, Equatable, Sendable {
    public var repIndex: Int
    /// One verdict for each error of the set's exercise.
    public var verdicts: [FormError: ErrorVerdict]
    /// The highest-priority error found, which is the one spoken.
    public var cue: FormError?
    /// From capture of the frame that ended the rep to the rules' decision. Nil outside the live app.
    public var decisionLatencyMs: Double?

    public init(repIndex: Int, verdicts: [FormError: ErrorVerdict], cue: FormError?, decisionLatencyMs: Double? = nil) {
        self.repIndex = repIndex
        self.verdicts = verdicts
        self.cue = cue
        self.decisionLatencyMs = decisionLatencyMs
    }

    /// Errors found on this rep, in priority order.
    public var errorsFound: [FormError] {
        FormError.allCases.filter { verdicts[$0] == .present }.sorted { $0.priority < $1.priority }
    }

    enum CodingKeys: String, CodingKey {
        case repIndex, verdicts, cue, decisionLatencyMs
    }

    /// Writes missing values as explicit nulls so pandas sees a consistent shape.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(repIndex, forKey: .repIndex)
        try container.encode(verdicts, forKey: .verdicts)
        try container.encode(cue, forKey: .cue)
        try container.encode(decisionLatencyMs, forKey: .decisionLatencyMs)
    }
}

/// One smoothed pose and its timestamp.
public struct PoseSample: Sendable {
    public var ptsMs: Int64
    public var pose: PoseFrame

    public init(ptsMs: Int64, pose: PoseFrame) {
        self.ptsMs = ptsMs
        self.pose = pose
    }
}

/// Starting thresholds for the rule baseline, from the criteria in `docs/error-taxonomy.md`.
/// Like `RepThresholds`, these are estimates to tune once labeled reps exist.
public struct FormRuleThresholds: Codable, Equatable, Sendable {
    public var minVisibility = 0.5
    /// Below this share of a rep's frames with the needed joints visible, the verdict is "can't tell".
    public var minTrackedFraction = 0.5
    /// How long an error must last within a rep, so a brief wobble isn't flagged.
    public var errorHoldSeconds = 0.2
    /// How long the deepest or highest point must last; shorter, since the bottom of a rep is brief.
    public var rangeHoldSeconds = 0.1

    /// Knee inside the hip-to-ankle line, in shoulder widths. Was 0.2 until December 12, 2026, above every
    /// real rep: on T01's December 12 front squats, deliberate knee valgus measured 0.09 to 0.16 and clean
    /// reps at most 0.03.
    public var kneeValgusShoulderWidths = 0.06
    /// Torso angle from vertical at the bottom; past 45 it's closer to horizontal than vertical.
    public var forwardLeanDegrees = 45.0
    /// Rise of the heel-to-toe line above its flattest angle in the rep.
    public var heelLiftDegrees = 12.0
    /// Thigh angle above horizontal at the deepest point; zero is a parallel squat.
    public var squatDepthThighDegrees = 20.0
    /// Front view: the 3D knee angle must close at least this far at the deepest point. On the team's first
    /// sets, full squats reached 52 to 69 from the front, and shallow ones seen from the side stopped near 100.
    public var squatDepthFrontKneeDegrees = 85.0

    /// Hip distance below the shoulder-to-ankle line, in body lengths.
    public var hipSagBodyLengths = 0.07
    /// Hip distance above that line, in body lengths.
    public var hipPikeBodyLengths = 0.08
    /// Upper arm angle from the torso at the bottom, measured in the plane of the back. Was 75 until
    /// December 12, 2026: MediaPipe's 3D landmarks read the angle low from the front, and on T01's December 12
    /// front push-ups deliberate flare measured 48 to 61 and the correct set 31 to 54.
    public var elbowFlareDegrees = 55.0
    /// The elbow must bend at least this far at the bottom.
    public var pushupBottomElbowDegrees = 100.0
    /// The elbow must straighten at least this far at the top. A rep runs from just after the top to just as
    /// the arms lock again, so only a frame or two show the lockout: on T01's November 10 side-view push-ups the
    /// image angle peaked at 162 to 168, but held for 0.1 s it was 153 to 158 (December 12, 2026).
    public var pushupTopElbowDegrees = 150.0

    /// Wrist-to-nose distance that counts as hands at the head.
    public var handsAtHeadMeters = 0.25
    /// Rise in the neck's angle from the torso, above its most neutral point in the rep.
    public var neckFlexionDegrees = 35.0
    /// Ankle rise off the floor, in shin lengths.
    public var feetLiftShinLengths = 0.15
    /// Torso angle above horizontal that the top of a sit-up must reach.
    public var situpTopTorsoDegrees = 60.0
    /// Torso angle above horizontal that the bottom must return below.
    public var situpBottomTorsoDegrees = 25.0

    public init() {}

    /// A threshold missing from an older set file keeps its default.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fields: [(CodingKeys, WritableKeyPath<FormRuleThresholds, Double>)] = [
            (.minVisibility, \.minVisibility), (.minTrackedFraction, \.minTrackedFraction),
            (.errorHoldSeconds, \.errorHoldSeconds), (.rangeHoldSeconds, \.rangeHoldSeconds),
            (.kneeValgusShoulderWidths, \.kneeValgusShoulderWidths), (.forwardLeanDegrees, \.forwardLeanDegrees),
            (.heelLiftDegrees, \.heelLiftDegrees), (.squatDepthThighDegrees, \.squatDepthThighDegrees),
            (.squatDepthFrontKneeDegrees, \.squatDepthFrontKneeDegrees),
            (.hipSagBodyLengths, \.hipSagBodyLengths), (.hipPikeBodyLengths, \.hipPikeBodyLengths),
            (.elbowFlareDegrees, \.elbowFlareDegrees), (.pushupBottomElbowDegrees, \.pushupBottomElbowDegrees),
            (.pushupTopElbowDegrees, \.pushupTopElbowDegrees), (.handsAtHeadMeters, \.handsAtHeadMeters),
            (.neckFlexionDegrees, \.neckFlexionDegrees), (.feetLiftShinLengths, \.feetLiftShinLengths),
            (.situpTopTorsoDegrees, \.situpTopTorsoDegrees), (.situpBottomTorsoDegrees, \.situpBottomTorsoDegrees),
        ]
        for (key, path) in fields {
            if let value = try container.decodeIfPresent(Double.self, forKey: key) {
                self[keyPath: path] = value
            }
        }
    }
}

/// Hand-written checks for each form error, run once a rep ends. This is the baseline the trained classifier is compared with.
///
/// Side views measure in the image, where the movement is in plane. Front views use MediaPipe's metric 3D landmarks,
/// since depth is what a head-on camera loses.
public struct FormRules: Sendable {
    private enum Side: CaseIterable {
        case left
        case right

        var shoulder: Joint { self == .left ? .leftShoulder : .rightShoulder }
        var elbow: Joint { self == .left ? .leftElbow : .rightElbow }
        var wrist: Joint { self == .left ? .leftWrist : .rightWrist }
        var hip: Joint { self == .left ? .leftHip : .rightHip }
        var knee: Joint { self == .left ? .leftKnee : .rightKnee }
        var ankle: Joint { self == .left ? .leftAnkle : .rightAnkle }
        var heel: Joint { self == .left ? .leftHeel : .rightHeel }
        var footIndex: Joint { self == .left ? .leftFootIndex : .rightFootIndex }
    }

    private typealias Series = [(ms: Int64, value: Double)]

    public let exercise: Exercise
    public let view: CameraView
    public let thresholds: FormRuleThresholds
    private let imageAspect: Double

    /// - Parameter imageAspect: image width divided by height, which makes normalized coordinates isotropic.
    public init(exercise: Exercise, view: CameraView, imageAspect: Double, thresholds: FormRuleThresholds = FormRuleThresholds()) {
        self.exercise = exercise
        self.view = view
        self.imageAspect = imageAspect
        self.thresholds = thresholds
    }

    /// Whether the rules judge this error from this view. Follows the Good and Moderate cells of the
    /// taxonomy's viewpoint columns; Poor ones are reported as "can't tell" rather than guessed.
    /// Squat depth is the exception: the taxonomy rates it Poor from the front, but the 3D knee angle
    /// measured there matched the side view on the team's first sets, so it's judged to test that.
    public static func isMeasurable(_ error: FormError, from view: CameraView) -> Bool {
        switch error {
        case .squatHeelsLift:
            // Off until it has a better measure: on the team's first side-view sets it flagged all 24 reps
            // while the heels stayed flat in the video.
            false
        case .squatKneeValgus, .pushupElbowFlare:
            view == .front
        // From the front the elbow angle is foreshortened: full push-ups on T01's December 12 front sets read
        // 104 to 112 degrees at the bottom even in 3D, so the rule flagged every clean rep (December 12, 2026).
        case .squatForwardLean, .pushupHipsSag, .pushupHipsPike, .situpFeetLift, .pushupPartialROM:
            view == .side
        case .squatInsufficientDepth, .situpNeckPull, .situpPartialROM:
            true
        }
    }

    /// - Parameter samples: smoothed poses covering at least the rep, with timestamps on the rep's clock.
    public func assess(rep: RepRecord, samples: [PoseSample]) -> RepAssessment {
        let window = samples.filter {
            $0.ptsMs >= rep.startPtsMs && $0.ptsMs <= rep.endPtsMs
                && $0.pose.landmarks.count >= PoseFrame.landmarkCount
                && $0.pose.world.count >= PoseFrame.landmarkCount
        }
        let errors = FormError.errors(for: exercise)
        var verdicts: [FormError: ErrorVerdict] = [:]
        for error in errors {
            verdicts[error] = Self.isMeasurable(error, from: view) ? verdict(for: error, rep: rep, window: window) : .cantTell
        }
        return RepAssessment(repIndex: rep.index, verdicts: verdicts, cue: errors.first { verdicts[$0] == .present })
    }

    // MARK: - Rules

    private func verdict(for error: FormError, rep: RepRecord, window: [PoseSample]) -> ErrorVerdict {
        let t = thresholds
        switch error {
        case .squatKneeValgus:
            return judge(window, kneeValgus) { sustainedMax($0, t.errorHoldSeconds) > t.kneeValgusShoulderWidths }

        case .squatForwardLean:
            let side = clearerSide(window) { [$0.shoulder, $0.hip] }
            return judge(window, { torsoLean($0, side) }) { sustainedMax($0, t.errorHoldSeconds) > t.forwardLeanDegrees }

        case .squatHeelsLift:
            let side = clearerSide(window) { [$0.heel, $0.footIndex] }
            return judge(window, { footPitch($0, side) }) {
                sustainedMax($0, t.errorHoldSeconds) - sustainedMin($0, t.errorHoldSeconds) > t.heelLiftDegrees
            }

        case .squatInsufficientDepth where view == .front:
            return judge(window, kneeAngle3D) { sustainedMin($0, t.rangeHoldSeconds) > t.squatDepthFrontKneeDegrees }

        case .squatInsufficientDepth:
            let side = clearerSide(window) { [$0.hip, $0.knee] }
            return judge(window, { thighAboveHorizontal($0, side) }) {
                sustainedMin($0, t.rangeHoldSeconds) > t.squatDepthThighDegrees
            }

        case .pushupHipsSag:
            let side = clearerSide(window) { [$0.shoulder, $0.hip, $0.ankle] }
            return judge(window, { hipDrop($0, side) }) { sustainedMax($0, t.errorHoldSeconds) > t.hipSagBodyLengths }

        case .pushupHipsPike:
            let side = clearerSide(window) { [$0.shoulder, $0.hip, $0.ankle] }
            return judge(window, { hipDrop($0, side) }) { -sustainedMin($0, t.errorHoldSeconds) > t.hipPikeBodyLengths }

        case .pushupElbowFlare:
            // The upper arm only lies in the plane of the back near the bottom; at the top it points at the floor.
            let quarter = (rep.endPtsMs - rep.startPtsMs) / 4
            let bottom = window.filter { abs($0.ptsMs - rep.bottomPtsMs) <= quarter }
            return judge(bottom, elbowFlare) { sustainedMax($0, t.errorHoldSeconds) > t.elbowFlareDegrees }

        case .pushupPartialROM:
            let side = clearerSide(window) { [$0.shoulder, $0.elbow, $0.wrist] }
            return judge(window, { elbowAngle($0, side) }) {
                sustainedMin($0, t.rangeHoldSeconds) > t.pushupBottomElbowDegrees
                    || sustainedMax($0, t.rangeHoldSeconds) < t.pushupTopElbowDegrees
            }

        case .situpNeckPull:
            // Pulling on the neck needs hands at the head; without them, the error can't happen.
            guard let hands = tracked(series(window, handsToNose), of: window) else { return .cantTell }
            guard sustainedMin(hands, t.errorHoldSeconds) < t.handsAtHeadMeters else { return .absent }
            let side = clearerSide(window) { [$0.shoulder, $0.hip] }
            return judge(window, { neckFlexion($0, side) }) {
                sustainedMax($0, t.errorHoldSeconds) - sustainedMin($0, t.errorHoldSeconds) > t.neckFlexionDegrees
            }

        case .situpFeetLift:
            let side = clearerSide(window) { [$0.knee, $0.ankle] }
            let shins = series(window) { shinLength($0, side) }.map(\.value).sorted()
            guard let ankles = tracked(series(window) { ankleY($0, side) }, of: window), !shins.isEmpty else { return .cantTell }
            let rise = sustainedMax(ankles, t.errorHoldSeconds) - sustainedMin(ankles, t.errorHoldSeconds)
            return rise / shins[shins.count / 2] > t.feetLiftShinLengths ? .present : .absent

        case .situpPartialROM:
            let side = clearerSide(window) { [$0.shoulder, $0.hip] }
            return judge(window, { torsoElevation($0, side) }) {
                sustainedMax($0, t.rangeHoldSeconds) < t.situpTopTorsoDegrees
                    || sustainedMin($0, t.rangeHoldSeconds) > t.situpBottomTorsoDegrees
            }
        }
    }

    // MARK: - Measurements

    /// How far the more caved-in knee sits inside the line from its hip to its ankle, in shoulder widths.
    private func kneeValgus(_ frame: PoseFrame) -> Double? {
        guard visible(frame, [.leftShoulder, .rightShoulder, .leftHip, .rightHip]) else { return nil }
        let shoulderWidth = Geometry.distance(image(frame, .leftShoulder), image(frame, .rightShoulder))
        guard shoulderWidth > 1e-4 else { return nil }
        let midline = (image(frame, .leftHip).x + image(frame, .rightHip).x) / 2

        let offsets = Side.allCases.compactMap { side -> Double? in
            guard visible(frame, [side.knee, side.ankle]) else { return nil }
            let hip = image(frame, side.hip)
            let knee = image(frame, side.knee)
            let ankle = image(frame, side.ankle)
            guard abs(ankle.y - hip.y) > 1e-4 else { return nil }
            let along = max(0, min(1, (knee.y - hip.y) / (ankle.y - hip.y)))
            let lineX = hip.x + along * (ankle.x - hip.x)
            let towardMidline: Double = lineX >= midline ? 1 : -1
            return (lineX - knee.x) * towardMidline
        }
        return offsets.max().map { $0 / shoulderWidth }
    }

    /// Torso angle from vertical, in degrees.
    private func torsoLean(_ frame: PoseFrame, _ side: Side) -> Double? {
        guard visible(frame, [side.shoulder, side.hip]) else { return nil }
        let shoulder = image(frame, side.shoulder)
        let hip = image(frame, side.hip)
        return degrees(atan2(abs(shoulder.x - hip.x), hip.y - shoulder.y))
    }

    /// Angle of the heel-to-toe line, positive when the heel is higher than the toe.
    private func footPitch(_ frame: PoseFrame, _ side: Side) -> Double? {
        guard visible(frame, [side.heel, side.footIndex]) else { return nil }
        let heel = image(frame, side.heel)
        let toe = image(frame, side.footIndex)
        return degrees(atan2(toe.y - heel.y, abs(toe.x - heel.x)))
    }

    /// Thigh angle above horizontal, positive while the hip is above the knee.
    private func thighAboveHorizontal(_ frame: PoseFrame, _ side: Side) -> Double? {
        guard visible(frame, [side.hip, side.knee]) else { return nil }
        let hip = image(frame, side.hip)
        let knee = image(frame, side.knee)
        return degrees(atan2(knee.y - hip.y, abs(knee.x - hip.x)))
    }

    /// The knee angle from the 3D landmarks, averaged over both legs, for a head-on view where the image hides depth.
    private func kneeAngle3D(_ frame: PoseFrame) -> Double? {
        let angles = Side.allCases.compactMap { side -> Double? in
            guard visible(frame, [side.hip, side.knee, side.ankle]) else { return nil }
            return Geometry.angle(world(frame, side.hip), at: world(frame, side.knee), world(frame, side.ankle))
        }
        return angles.isEmpty ? nil : angles.reduce(0, +) / Double(angles.count)
    }

    /// The hip's distance below the shoulder-to-ankle line, in body lengths; negative when above it.
    private func hipDrop(_ frame: PoseFrame, _ side: Side) -> Double? {
        guard visible(frame, [side.shoulder, side.hip, side.ankle]) else { return nil }
        let shoulder = image(frame, side.shoulder)
        let body = image(frame, side.ankle) - shoulder
        let hip = image(frame, side.hip) - shoulder
        let lengthSquared = body.x * body.x + body.y * body.y
        guard lengthSquared > 1e-8 else { return nil }
        // The 2D cross product is positive below the line when the feet are to the right; flip it otherwise.
        let feetDirection: Double = body.x >= 0 ? 1 : -1
        return (body.x * hip.y - body.y * hip.x) / lengthSquared * feetDirection
    }

    /// The wider of the two upper-arm angles from the torso, measured in the plane of the back.
    private func elbowFlare(_ frame: PoseFrame) -> Double? {
        guard visible(frame, [.leftShoulder, .rightShoulder, .leftHip, .rightHip]) else { return nil }
        let shoulders = Point3.midpoint(world(frame, .leftShoulder), world(frame, .rightShoulder))
        let hips = Point3.midpoint(world(frame, .leftHip), world(frame, .rightHip))
        guard let torso = (hips - shoulders).normalized else { return nil }
        let across = world(frame, .rightShoulder) - world(frame, .leftShoulder)
        guard let lateral = (across - torso * across.dot(torso)).normalized else { return nil }
        let backNormal = torso.cross(lateral)
        let origin = Point3(x: 0, y: 0)

        let angles = Side.allCases.compactMap { side -> Double? in
            guard visible(frame, [side.elbow]) else { return nil }
            let arm = world(frame, side.elbow) - world(frame, side.shoulder)
            let inPlane = arm - backNormal * arm.dot(backNormal)
            guard inPlane.length >= 0.5 * arm.length else { return nil }
            return Geometry.angle(inPlane, at: origin, torso)
        }
        return angles.max()
    }

    private func elbowAngle(_ frame: PoseFrame, _ side: Side) -> Double? {
        if view == .side {
            guard visible(frame, [side.shoulder, side.elbow, side.wrist]) else { return nil }
            return Geometry.angle(image(frame, side.shoulder), at: image(frame, side.elbow), image(frame, side.wrist))
        }
        // Head-on, both arms are equally visible, so average them.
        let angles = Side.allCases.compactMap { arm -> Double? in
            guard visible(frame, [arm.shoulder, arm.elbow, arm.wrist]) else { return nil }
            return Geometry.angle(world(frame, arm.shoulder), at: world(frame, arm.elbow), world(frame, arm.wrist))
        }
        return angles.isEmpty ? nil : angles.reduce(0, +) / Double(angles.count)
    }

    /// Distance from the nearer wrist to the nose, in meters.
    private func handsToNose(_ frame: PoseFrame) -> Double? {
        guard visible(frame, [.nose]) else { return nil }
        let nose = world(frame, .nose)
        // Hands behind the head are hidden but still in frame, so presence counts as well as visibility.
        let distances = [Joint.leftWrist, .rightWrist]
            .filter { Double(max(frame.landmarks[$0.rawValue].visibility, frame.landmarks[$0.rawValue].presence)) >= thresholds.minVisibility }
            .map { Geometry.distance(world(frame, $0), nose) }
        return distances.min()
    }

    /// Angle between the torso and the line from the shoulders to the nose; it grows as the chin tucks.
    private func neckFlexion(_ frame: PoseFrame, _ side: Side) -> Double? {
        let origin = Point3(x: 0, y: 0)
        if view == .side {
            guard visible(frame, [.nose, side.shoulder, side.hip]) else { return nil }
            let shoulder = image(frame, side.shoulder)
            return Geometry.angle(shoulder - image(frame, side.hip), at: origin, image(frame, .nose) - shoulder)
        }
        guard visible(frame, [.nose, .leftShoulder, .rightShoulder, .leftHip, .rightHip]) else { return nil }
        let shoulders = Point3.midpoint(world(frame, .leftShoulder), world(frame, .rightShoulder))
        let hips = Point3.midpoint(world(frame, .leftHip), world(frame, .rightHip))
        return Geometry.angle(shoulders - hips, at: origin, world(frame, .nose) - shoulders)
    }

    /// The ankle's image y, which shrinks as the foot rises.
    private func ankleY(_ frame: PoseFrame, _ side: Side) -> Double? {
        guard visible(frame, [side.knee, side.ankle]) else { return nil }
        return image(frame, side.ankle).y
    }

    private func shinLength(_ frame: PoseFrame, _ side: Side) -> Double? {
        guard visible(frame, [side.knee, side.ankle]) else { return nil }
        let length = Geometry.distance(image(frame, side.knee), image(frame, side.ankle))
        return length > 1e-4 ? length : nil
    }

    /// Torso angle above horizontal, from the hips to the shoulders.
    private func torsoElevation(_ frame: PoseFrame, _ side: Side) -> Double? {
        if view == .side {
            guard visible(frame, [side.shoulder, side.hip]) else { return nil }
            let shoulder = image(frame, side.shoulder)
            let hip = image(frame, side.hip)
            return degrees(atan2(hip.y - shoulder.y, abs(shoulder.x - hip.x)))
        }
        // Assumes the phone is level, so the camera's vertical axis is gravity.
        guard visible(frame, [.leftShoulder, .rightShoulder, .leftHip, .rightHip]) else { return nil }
        let shoulders = Point3.midpoint(world(frame, .leftShoulder), world(frame, .rightShoulder))
        let hips = Point3.midpoint(world(frame, .leftHip), world(frame, .rightHip))
        let torso = shoulders - hips
        return degrees(atan2(-torso.y, (torso.x * torso.x + torso.z * torso.z).squareRoot()))
    }

    // MARK: - Helpers

    /// Present or absent from `isError`, or "can't tell" when too little of the window was measurable.
    private func judge(_ window: [PoseSample], _ measure: (PoseFrame) -> Double?, _ isError: (Series) -> Bool) -> ErrorVerdict {
        guard let values = tracked(series(window, measure), of: window) else { return .cantTell }
        return isError(values) ? .present : .absent
    }

    private func series(_ window: [PoseSample], _ measure: (PoseFrame) -> Double?) -> Series {
        window.compactMap { sample in measure(sample.pose).map { (sample.ptsMs, $0) } }
    }

    private func tracked(_ values: Series, of window: [PoseSample]) -> Series? {
        guard values.count >= 5, Double(values.count) >= thresholds.minTrackedFraction * Double(window.count) else { return nil }
        return values
    }

    /// The highest level the measurement reached for at least `seconds` in total, which ignores one-frame spikes.
    private func sustainedMax(_ values: Series, _ seconds: Double) -> Double {
        values.map(\.value).sorted(by: >)[holdIndex(values, seconds)]
    }

    /// The lowest level the measurement reached for at least `seconds` in total.
    private func sustainedMin(_ values: Series, _ seconds: Double) -> Double {
        values.map(\.value).sorted(by: <)[holdIndex(values, seconds)]
    }

    private func holdIndex(_ values: Series, _ seconds: Double) -> Int {
        guard let first = values.first, let last = values.last, last.ms > first.ms else { return 0 }
        let framesPerSecond = Double(values.count - 1) / (Double(last.ms - first.ms) / 1000)
        let frames = Int((seconds * framesPerSecond).rounded(.up))
        return min(max(frames - 1, 0), values.count - 1)
    }

    /// The side facing the camera in a side view, by mean visibility of the given joints across the rep.
    private func clearerSide(_ window: [PoseSample], _ joints: (Side) -> [Joint]) -> Side {
        func score(_ side: Side) -> Double {
            window.reduce(0) { total, sample in
                total + joints(side).reduce(0) { $0 + Double(sample.pose.landmarks[$1.rawValue].visibility) }
            }
        }
        return score(.left) >= score(.right) ? .left : .right
    }

    private func visible(_ frame: PoseFrame, _ joints: [Joint]) -> Bool {
        frame.isVisible(joints, minVisibility: thresholds.minVisibility)
    }

    private func image(_ frame: PoseFrame, _ joint: Joint) -> Point3 {
        frame.imagePoint(joint, aspect: imageAspect)
    }

    private func world(_ frame: PoseFrame, _ joint: Joint) -> Point3 {
        frame.worldPoint(joint)
    }

    private func degrees(_ radians: Double) -> Double {
        radians * 180 / .pi
    }
}

/// Keeps the same cue from being spoken on every rep; a different cue is spoken right away.
public struct CueCooldown: Sendable {
    public var seconds: Double
    private var lastSpoken: [FormError: Double] = [:]

    public init(seconds: Double = 8) {
        self.seconds = seconds
    }

    /// Records the cue as spoken when it returns true.
    public mutating func shouldSpeak(_ cue: FormError, at time: Double) -> Bool {
        if let last = lastSpoken[cue], time - last < seconds {
            return false
        }
        lastSpoken[cue] = time
        return true
    }

    public mutating func reset() {
        lastSpoken = [:]
    }
}
