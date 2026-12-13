import Foundation

/// Decides when to ask the person to step back into the picture: only after the joints the exercise needs have been
/// out of view for about a second, so a joint that drops out for a frame or two doesn't make the hint flicker.
public struct FramingMonitor: Sendable {
    public enum Problem: Equatable, Sendable {
        /// No person was found.
        case noPerson
        /// A person was found, but some joints the exercise needs are hidden or outside the picture.
        case partlyOutOfFrame
    }

    public var showAfterSeconds: Double
    public var hideAfterSeconds: Double
    /// The same cutoff the rep counter and the rules use.
    public var minVisibility: Double

    public private(set) var hint: Problem?
    private var problemSince: Double?
    private var fineSince: Double?

    public init(showAfterSeconds: Double = 1, hideAfterSeconds: Double = 0.3, minVisibility: Double = 0.5) {
        self.showAfterSeconds = showAfterSeconds
        self.hideAfterSeconds = hideAfterSeconds
        self.minVisibility = minVisibility
    }

    /// Returns the hint to show now, if any.
    ///
    /// - Parameter time: seconds on any steadily increasing clock.
    public mutating func update(_ pose: PoseFrame?, exercise: Exercise, view: CameraView, at time: Double) -> Problem? {
        if let problem = Self.problem(with: pose, exercise: exercise, view: view, minVisibility: minVisibility) {
            fineSince = nil
            let since = problemSince ?? time
            problemSince = since
            if time - since >= showAfterSeconds {
                hint = problem
            }
        } else {
            problemSince = nil
            if hint != nil {
                let since = fineSince ?? time
                fineSince = since
                if time - since >= hideAfterSeconds {
                    hint = nil
                    fineSince = nil
                }
            }
        }
        return hint
    }

    public mutating func reset() {
        hint = nil
        problemSince = nil
        fineSince = nil
    }

    /// What's wrong with this one pose, without waiting.
    public static func problem(with pose: PoseFrame?, exercise: Exercise, view: CameraView, minVisibility: Double = 0.5) -> Problem? {
        guard let pose, pose.landmarks.count >= PoseFrame.landmarkCount else { return .noPerson }
        let framed = keyJoints(for: exercise, view: view).contains { joints in
            joints.allSatisfy { joint in
                let landmark = pose.landmarks[joint.rawValue]
                return Double(landmark.visibility) >= minVisibility && (0...1).contains(landmark.x) && (0...1).contains(landmark.y)
            }
        }
        return framed ? nil : .partlyOutOfFrame
    }

    /// The joints the rep counter and the rules need, as alternatives: any one fully in view is enough. A front view
    /// needs both sides. A side view needs only one, since the far side is hidden behind the body.
    public static func keyJoints(for exercise: Exercise, view: CameraView) -> [[Joint]] {
        let pairs: [(left: Joint, right: Joint)]
        let shoulders = (Joint.leftShoulder, Joint.rightShoulder)
        let elbows = (Joint.leftElbow, Joint.rightElbow)
        let wrists = (Joint.leftWrist, Joint.rightWrist)
        let hips = (Joint.leftHip, Joint.rightHip)
        let knees = (Joint.leftKnee, Joint.rightKnee)
        let ankles = (Joint.leftAnkle, Joint.rightAnkle)
        switch (exercise, view) {
        case (.squat, _): pairs = [shoulders, hips, knees, ankles]
        // Head-on, the legs are hidden behind the body, and the rep counter only uses the shoulders and wrists.
        case (.pushup, .front): pairs = [shoulders, elbows, wrists]
        case (.pushup, .side): pairs = [shoulders, elbows, wrists, hips, ankles]
        // From the feet, the knees hide the hips at the top of each rep, so they're left out.
        case (.situp, .front): pairs = [shoulders, hips]
        case (.situp, .side): pairs = [shoulders, hips, knees, ankles]
        }
        switch view {
        case .front: return [pairs.flatMap { [$0.left, $0.right] }]
        case .side: return [pairs.map(\.left), pairs.map(\.right)]
        }
    }
}

/// Where to put the phone for an exercise and view. These are the placements from recording day
/// (`docs/recording-day.md`), which gave whole-body landmarks from both views.
public struct PhonePlacement: Equatable, Sendable {
    public enum Orientation: String, Sendable {
        case portrait
        case landscape

        public var displayName: String { rawValue.capitalized }
    }

    public var exercise: Exercise
    public var view: CameraView
    public var orientation: Orientation
    /// From the phone to the person, in meters.
    public var distanceMeters: ClosedRange<Double>
    /// The phone's height off the floor, in meters.
    public var heightMeters: ClosedRange<Double>
    /// Short labels for the setup chips, such as "2.5–3 m", "Hip height", and "Facing you".
    public var distanceLabel: String
    public var heightLabel: String
    public var aimLabel: String
    /// Sentences for the setup guide, in order.
    public var steps: [String]

    public static func recommended(for exercise: Exercise, view: CameraView) -> PhonePlacement {
        let orientation: Orientation = exercise == .squat ? .portrait : .landscape
        let distance: ClosedRange<Double>
        let height: ClosedRange<Double>
        let heightLabel: String
        let aimLabel: String
        let placement: String
        let check: String
        switch (exercise, view) {
        case (.squat, .front):
            (distance, height, heightLabel, aimLabel) = (2.5...3, 0.8...1, "Hip height", "Facing you")
            placement = "Stand it 2.5 to 3 m in front of you, at hip height, facing you."
        case (.squat, .side):
            (distance, height, heightLabel, aimLabel) = (2.5...3, 0.8...1, "Hip height", "At your side")
            placement = "Stand it 2.5 to 3 m to your side, at hip height, square to you."
        case (.pushup, .front):
            (distance, height, heightLabel, aimLabel) = (1.5...2, 0...0.2, "On the floor", "Ahead of your hands")
            placement = "Put it on the floor or a low box, 1.5 to 2 m ahead of your hands, tilted up a little."
        case (.situp, .front):
            (distance, height, heightLabel, aimLabel) = (1.5...2, 0.3...0.5, "30–50 cm high", "At your feet")
            placement = "Put it past your feet, 1.5 to 2 m away, 30 to 50 cm off the floor."
        case (.pushup, .side), (.situp, .side):
            (distance, height, heightLabel, aimLabel) = (2...3, 0.3...0.5, "30–50 cm high", "At your side")
            placement = "Stand it 2 to 3 m to your side, 30 to 50 cm off the floor, square to you."
        }
        switch (exercise, view) {
        case (.pushup, .front): check = "Check that the skeleton covers your shoulders and both arms."
        case (.situp, .front): check = "Check that the skeleton covers your shoulders and hips."
        default: check = "Check that the skeleton covers your whole body, feet included."
        }
        return PhonePlacement(
            exercise: exercise,
            view: view,
            orientation: orientation,
            distanceMeters: distance,
            heightMeters: height,
            distanceLabel: Self.label(distance),
            heightLabel: heightLabel,
            aimLabel: aimLabel,
            steps: [
                // The app locks the orientation for the set, so turning the phone later doesn't help.
                "Turn the phone to \(orientation.rawValue) before you start. It stays that way for the whole set.",
                placement,
                check,
                "Use even light, with no bright window behind you.",
            ]
        )
    }

    private static func label(_ meters: ClosedRange<Double>) -> String {
        func number(_ value: Double) -> String {
            value.rounded() == value ? String(Int(value)) : String(format: "%.1f", value)
        }
        return "\(number(meters.lowerBound))–\(number(meters.upperBound)) m"
    }
}
