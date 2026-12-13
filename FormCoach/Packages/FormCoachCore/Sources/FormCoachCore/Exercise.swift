public enum Exercise: String, Codable, CaseIterable, Sendable, Identifiable {
    case squat
    case pushup
    case situp

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .squat: "Squat"
        case .pushup: "Push-up"
        case .situp: "Sit-up"
        }
    }
}

public enum CameraView: String, Codable, CaseIterable, Sendable, Identifiable {
    case front
    case side

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .front: "Front"
        case .side: "Side"
        }
    }
}

/// How the participant was asked to perform a set; natural sets form the test data for acted-error bias.
public enum SetIntent: String, Codable, CaseIterable, Sendable, Identifiable {
    case correct
    case deliberate
    case natural

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .correct: "Correct"
        case .deliberate: "Deliberate error"
        case .natural: "Natural"
        }
    }
}

/// The form errors from `docs/error-taxonomy.md`. Raw values are the stable IDs used in data files.
public enum FormError: String, Codable, CaseIterable, Sendable, Identifiable {
    case squatKneeValgus = "squat_knee_valgus"
    case squatForwardLean = "squat_forward_lean"
    case squatHeelsLift = "squat_heels_lift"
    case squatInsufficientDepth = "squat_insufficient_depth"
    case pushupHipsSag = "pushup_hips_sag"
    case pushupHipsPike = "pushup_hips_pike"
    case pushupElbowFlare = "pushup_elbow_flare"
    case pushupPartialROM = "pushup_partial_rom"
    case situpNeckPull = "situp_neck_pull"
    case situpFeetLift = "situp_feet_lift"
    case situpPartialROM = "situp_partial_rom"

    public var id: String { rawValue }

    public var exercise: Exercise {
        switch self {
        case .squatKneeValgus, .squatForwardLean, .squatHeelsLift, .squatInsufficientDepth: .squat
        case .pushupHipsSag, .pushupHipsPike, .pushupElbowFlare, .pushupPartialROM: .pushup
        case .situpNeckPull, .situpFeetLift, .situpPartialROM: .situp
        }
    }

    /// Lower values are spoken first when a rep has several errors.
    public var priority: Int {
        switch self {
        case .squatKneeValgus, .pushupHipsSag, .situpNeckPull: 1
        case .squatForwardLean, .pushupHipsPike, .situpFeetLift: 2
        case .squatHeelsLift, .pushupElbowFlare, .situpPartialROM: 3
        case .squatInsufficientDepth, .pushupPartialROM: 4
        }
    }

    public var displayName: String {
        switch self {
        case .squatKneeValgus: "Knees caving in"
        case .squatForwardLean: "Excessive forward lean"
        case .squatHeelsLift: "Heels lifting"
        case .squatInsufficientDepth: "Insufficient depth"
        case .pushupHipsSag: "Hips sagging"
        case .pushupHipsPike: "Hips piked"
        case .pushupElbowFlare: "Elbows flaring"
        case .pushupPartialROM: "Partial range of motion"
        case .situpNeckPull: "Pulling on the neck"
        case .situpFeetLift: "Feet lifting"
        case .situpPartialROM: "Incomplete range of motion"
        }
    }

    /// The coaching cue from the taxonomy, spoken after a rep with this error.
    public var spokenCue: String {
        switch self {
        case .squatKneeValgus: "Push your knees out"
        case .squatForwardLean: "Keep your chest up"
        case .squatHeelsLift: "Keep your heels down"
        case .squatInsufficientDepth: "Go a little lower"
        case .pushupHipsSag: "Lift your hips"
        case .pushupHipsPike: "Lower your hips"
        case .pushupElbowFlare: "Tuck your elbows"
        case .pushupPartialROM: "Go all the way down"
        case .situpNeckPull: "Relax your neck"
        case .situpFeetLift: "Keep your feet down"
        case .situpPartialROM: "Come all the way up"
        }
    }

    /// A sentence or two on fixing the error, shown after a set where it was the most common. Longer than the
    /// spoken cue, since it's read at rest rather than heard mid-rep.
    public var tip: String {
        switch self {
        case .squatKneeValgus: "Push your knees out so they track over your toes, on the way down and up."
        case .squatForwardLean: "Keep your chest up and your weight over the middle of your feet."
        case .squatHeelsLift: "Keep your weight back over your mid-foot so your heels stay on the floor."
        case .squatInsufficientDepth: "Sit lower, until your hips are about level with your knees."
        case .pushupHipsSag: "Brace your stomach and squeeze your glutes so your body stays in a straight line."
        case .pushupHipsPike: "Lower your hips until your shoulders, hips, and ankles line up."
        case .pushupElbowFlare: "Keep your elbows about 45 degrees from your sides, not straight out."
        case .pushupPartialROM: "Lower until your elbows reach about 90 degrees, then straighten your arms at the top."
        case .situpNeckPull: "Rest your fingertips lightly by your head and lead with your chest, not your hands."
        case .situpFeetLift: "Keep your heels on the floor. Slow down if your feet start to lift."
        case .situpPartialROM: "Come up until you're nearly upright, then lower your shoulders all the way down."
        }
    }

    public static func errors(for exercise: Exercise) -> [FormError] {
        allCases.filter { $0.exercise == exercise }.sorted { $0.priority < $1.priority }
    }
}
