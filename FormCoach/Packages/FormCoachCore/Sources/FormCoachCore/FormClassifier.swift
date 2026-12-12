import Foundation

/// Which result drives the on-screen feedback and the spoken cue.
public enum FeedbackSource: String, Codable, CaseIterable, Sendable, Identifiable {
    case rules
    case model

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .rules: "Rules"
        case .model: "Model"
        }
    }
}

/// The trained classifier's result for one rep, saved next to the rules' verdicts.
public struct ModelAssessment: Codable, Equatable, Sendable {
    public var repIndex: Int
    /// The model file's name, such as `FormCoach_squat_cnn_int8`.
    public var model: String
    /// The model's probability for each error of the set's exercise, from 0 to 1.
    public var probabilities: [FormError: Float]
    /// Errors at or above this probability count as present.
    public var threshold: Double
    /// Time to compute the rep's features and run the model, in milliseconds.
    public var latencyMs: Double

    public init(repIndex: Int, model: String, probabilities: [FormError: Float], threshold: Double, latencyMs: Double) {
        self.repIndex = repIndex
        self.model = model
        self.probabilities = probabilities
        self.threshold = threshold
        self.latencyMs = latencyMs
    }

    /// Errors the model found on this rep, in priority order.
    public var errorsFound: [FormError] {
        probabilities.filter { Double($0.value) >= threshold }.keys.sorted { $0.priority < $1.priority }
    }

    /// The highest-priority error found, which is the one spoken, as with the rules.
    public var cue: FormError? { errorsFound.first }
}

/// What `analysis/export_model.py` writes next to each Core ML model, as `<model name without precision>.json`.
public struct ClassifierMetadata: Codable, Equatable, Sendable {
    public var exercise: Exercise
    /// The errors, in the order of the model's outputs.
    public var errors: [FormError]
    /// `cnn` takes a rep's sequence of frame features; `mlp` takes its summary features.
    public var model: String
    public var featureVersion: Int
    public var framesPerRep: Int
    /// The model's inputs, in order.
    public var features: [String]
    public var threshold: Double
    /// Participant codes of the people the model was trained on.
    public var trainedOn: [String]?
    public var reps: Int?

    public init(
        exercise: Exercise,
        errors: [FormError],
        model: String,
        featureVersion: Int,
        framesPerRep: Int,
        features: [String],
        threshold: Double,
        trainedOn: [String]? = nil,
        reps: Int? = nil
    ) {
        self.exercise = exercise
        self.errors = errors
        self.model = model
        self.featureVersion = featureVersion
        self.framesPerRep = framesPerRep
        self.features = features
        self.threshold = threshold
        self.trainedOn = trainedOn
        self.reps = reps
    }

    public var isSequenceModel: Bool { model == "cnn" }

    /// The input this app computes for the model, so `features` must equal it.
    public var expectedFeatures: [String] {
        isSequenceModel ? RepFeatures.sequenceInputNames : RepFeatures.summaryInputNames
    }

    /// The shape of the model's `features` input.
    public var inputShape: [Int] {
        isSequenceModel ? [1, features.count, framesPerRep] : [1, features.count]
    }

    /// Reasons the model can't be trusted with this app's features, or none when it matches.
    public func problems(for exercise: Exercise) -> [String] {
        var problems: [String] = []
        if model != "cnn" && model != "mlp" {
            problems.append("unknown model kind \"\(model)\"; expected cnn or mlp")
        }
        if self.exercise != exercise {
            problems.append("trained for \(self.exercise.rawValue), not \(exercise.rawValue)")
        }
        if featureVersion != RepFeatures.version {
            problems.append("feature version \(featureVersion), but the app computes version \(RepFeatures.version)")
        }
        if framesPerRep != RepFeatures.framesPerRep {
            problems.append("\(framesPerRep) frames per rep, but the app resamples to \(RepFeatures.framesPerRep)")
        }
        if features != expectedFeatures {
            if let index = zip(features, expectedFeatures).enumerated().first(where: { $0.element.0 != $0.element.1 })?.offset {
                problems.append("feature \(index) is \"\(features[index])\", but the app computes \"\(expectedFeatures[index])\"")
            } else {
                problems.append("\(features.count) features, but the app computes \(expectedFeatures.count)")
            }
        }
        if errors.isEmpty || Set(errors).count != errors.count {
            problems.append("its error list is empty or has repeats")
        }
        if let stray = errors.first(where: { $0.exercise != exercise }) {
            problems.append("its errors include \(stray.rawValue), which isn't a \(exercise.rawValue) error")
        }
        if !(threshold > 0 && threshold < 1) {
            problems.append("threshold \(threshold) is outside 0 to 1")
        }
        return problems
    }
}

public enum FormClassifierError: Error, LocalizedError, Equatable {
    case mismatch(model: String, problems: [String])
    case wrongOutputCount(model: String, expected: Int, got: Int)
    case notFinite(model: String)

    public var errorDescription: String? {
        switch self {
        case .mismatch(let model, let problems):
            "\(model) doesn't match the app's features: \(problems.joined(separator: "; "))."
        case .wrongOutputCount(let model, let expected, let got):
            "\(model) returned \(got) probabilities instead of \(expected)."
        case .notFinite(let model):
            "\(model) returned a probability that isn't a number."
        }
    }
}

/// A trained form classifier. The model call itself is passed in, so this package stays free of Core ML: the app
/// and `formcoach-replay` wrap an `MLModel`, and tests use a stand-in.
public struct FormClassifier: Sendable {
    /// Takes the model's input, flattened, and its shape; returns one probability per error.
    public typealias Predict = @Sendable (_ input: [Float], _ shape: [Int]) throws -> [Float]

    /// The model file's name, saved with each result.
    public let name: String
    public let metadata: ClassifierMetadata
    private let predict: Predict

    /// Throws when the metadata doesn't match the features this app computes for `exercise`.
    public init(name: String, metadata: ClassifierMetadata, exercise: Exercise, predict: @escaping Predict) throws {
        let problems = metadata.problems(for: exercise)
        guard problems.isEmpty else { throw FormClassifierError.mismatch(model: name, problems: problems) }
        self.name = name
        self.metadata = metadata
        self.predict = predict
    }

    /// The model's input for a rep, flattened, in the order `metadata.inputShape` describes.
    public func input(for features: RepFeatures, view: CameraView) -> [Float] {
        metadata.isSequenceModel ? features.sequenceInput(view: view) : features.summaryInput(view: view)
    }

    /// Runs the model on one rep. Nil when none of the rep's frames has a pose.
    ///
    /// - Parameter frames: raw poses, not smoothed ones, covering at least the rep, on the rep's clock.
    public func assess(rep: RepRecord, frames: [SetRecord.Frame], width: Int, height: Int, view: CameraView) throws -> ModelAssessment? {
        let clock = ContinuousClock()
        let started = clock.now
        guard let features = RepFeatures(rep: rep, frames: frames, width: width, height: height) else { return nil }
        let probabilities = try predict(input(for: features, view: view), metadata.inputShape)
        let elapsed = started.duration(to: clock.now)
        guard probabilities.count == metadata.errors.count else {
            throw FormClassifierError.wrongOutputCount(model: name, expected: metadata.errors.count, got: probabilities.count)
        }
        // A degenerate pose can overflow the model's 16-bit math. JSON can't hold NaN, so a NaN here would stop the
        // whole set from saving; the rep goes without a model result instead.
        guard probabilities.allSatisfy(\.isFinite) else { throw FormClassifierError.notFinite(model: name) }
        return ModelAssessment(
            repIndex: rep.index,
            model: name,
            probabilities: Dictionary(uniqueKeysWithValues: zip(metadata.errors, probabilities)),
            threshold: metadata.threshold,
            latencyMs: elapsed.milliseconds
        )
    }

    /// Runs the model once on made-up input, so the first real rep isn't slowed by Core ML's setup.
    public func warmUp() throws {
        let shape = metadata.inputShape
        _ = try predict([Float](repeating: 0, count: shape.reduce(1, *)), shape)
    }
}

extension Duration {
    public var milliseconds: Double {
        Double(components.seconds) * 1000 + Double(components.attoseconds) / 1e15
    }
}
