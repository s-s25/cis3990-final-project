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

    public static func errors(for exercise: Exercise) -> [FormError] {
        allCases.filter { $0.exercise == exercise }.sorted { $0.priority < $1.priority }
    }
}
