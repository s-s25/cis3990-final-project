import CoreML
import FormCoachCore
import Foundation
import OSLog

/// Whether an exercise's trained model can give feedback.
nonisolated enum ClassifierStatus: Equatable, Sendable {
    case loading
    case ready(model: String)
    /// Says why, as the start of a sentence: "There's no sit-up model".
    case unavailable(String)
}

/// Loads the trained form classifiers bundled in `Classifier/Models/` and runs them with Core ML.
///
/// Xcode compiles each `.mlpackage` into the app as `.mlmodelc`. The models are loaded by file name, not through
/// the classes Xcode generates, so a retrained model is a drop-in: re-export it with `analysis/export_model.py
/// export` and replace the `.mlpackage` and its `.json` here, keeping the names. Each model is checked against its
/// metadata and against the features this app computes, and is left out, with a fault in the log, if they differ.
nonisolated enum BundledClassifiers {
    /// The model and metadata files for each exercise, without extensions. Sit-ups have no model.
    static let files: [Exercise: (model: String, metadata: String)] = [
        .squat: ("FormCoach_squat_cnn_int8", "FormCoach_squat_cnn"),
        .pushup: ("FormCoach_pushup_cnn_int8", "FormCoach_pushup_cnn"),
    ]

    struct Loaded: Sendable {
        var classifiers: [Exercise: FormClassifier] = [:]
        var status: [Exercise: ClassifierStatus] = [:]
    }

    private static let logger = Logger(subsystem: "edu.upenn.cis3990.FormCoach", category: "classifier")

    /// Loads every bundled model and runs each once, so the first rep isn't slowed by Core ML's setup.
    static func load(from bundle: Bundle = .main) -> Loaded {
        var loaded = Loaded()
        for exercise in Exercise.allCases {
            let name = exercise.displayName.lowercased()
            guard let files = files[exercise] else {
                loaded.status[exercise] = .unavailable("There's no \(name) model")
                continue
            }
            do {
                let started = ContinuousClock.now
                let classifier = try load(exercise, model: files.model, metadata: files.metadata, from: bundle)
                try classifier.warmUp()
                let milliseconds = started.duration(to: .now).milliseconds
                loaded.classifiers[exercise] = classifier
                loaded.status[exercise] = .ready(model: files.model)
                let people = classifier.metadata.trainedOn?.count ?? 0
                logger.info("Loaded \(files.model, privacy: .public) in \(milliseconds, format: .fixed(precision: 1)) ms, trained on \(people) people")
            } catch {
                loaded.status[exercise] = .unavailable("The \(name) model didn't load")
                logger.fault("The \(name) model can't be used, so the rules will give feedback: \(error.localizedDescription, privacy: .public)")
            }
        }
        return loaded
    }

    private static func load(_ exercise: Exercise, model name: String, metadata metadataName: String, from bundle: Bundle) throws -> FormClassifier {
        guard let modelURL = bundle.url(forResource: name, withExtension: "mlmodelc") else {
            throw LoadError.missing("\(name).mlmodelc")
        }
        guard let metadataURL = bundle.url(forResource: metadataName, withExtension: "json") else {
            throw LoadError.missing("\(metadataName).json")
        }
        let metadata = try JSONDecoder().decode(ClassifierMetadata.self, from: Data(contentsOf: metadataURL))
        let model = try MLModel(contentsOf: modelURL, configuration: MLModelConfiguration())
        let runner = try CoreMLRunner(model: model, name: name, metadata: metadata)
        return try FormClassifier(name: name, metadata: metadata, exercise: exercise) { input, shape in
            try runner.predict(input, shape: shape)
        }
    }

    enum LoadError: Error, LocalizedError {
        case missing(String)

        var errorDescription: String? {
            switch self {
            case .missing(let file): "\(file) is missing from the app."
            }
        }
    }
}

/// One Core ML model with a `features` input and a `probabilities` output, as `analysis/export_model.py` makes them.
///
/// `MLModel` isn't marked Sendable, but Core ML allows predictions from any thread; the app only calls it from the
/// pipeline's queue.
nonisolated final class CoreMLRunner: @unchecked Sendable {
    private let model: MLModel
    private let name: String

    /// Throws when the model's inputs or outputs don't have the shape its metadata describes.
    init(model: MLModel, name: String, metadata: ClassifierMetadata) throws {
        let description = model.modelDescription
        let input = description.inputDescriptionsByName["features"]?.multiArrayConstraint
        let output = description.outputDescriptionsByName["probabilities"]?.multiArrayConstraint
        guard let input, input.shape.map(\.intValue) == metadata.inputShape else {
            throw ShapeError(model: name, detail: "input `features` should have shape \(metadata.inputShape)")
        }
        // Some exports leave the output's shape unset; when it is set, it must match.
        guard let output, output.shape.isEmpty || output.shape.map(\.intValue) == [1, metadata.errors.count] else {
            throw ShapeError(model: name, detail: "output `probabilities` should have shape [1, \(metadata.errors.count)]")
        }
        self.model = model
        self.name = name
    }

    func predict(_ input: [Float], shape: [Int]) throws -> [Float] {
        let features = MLMultiArray(MLShapedArray<Float>(scalars: input, shape: shape))
        let provider = try MLDictionaryFeatureProvider(dictionary: ["features": MLFeatureValue(multiArray: features)])
        guard let probabilities = try model.prediction(from: provider).featureValue(for: "probabilities")?.multiArrayValue else {
            throw ShapeError(model: name, detail: "the prediction has no `probabilities`")
        }
        // Read by index rather than from raw memory, which works whatever the output's type and strides.
        let leading = [NSNumber](repeating: 0, count: max(probabilities.shape.count - 1, 0))
        let count = probabilities.shape.last?.intValue ?? 0
        return (0..<count).map { probabilities[leading + [NSNumber(value: $0)]].floatValue }
    }

    struct ShapeError: Error, LocalizedError {
        var model: String
        var detail: String

        var errorDescription: String? { "\(model) doesn't fit the app: \(detail)." }
    }
}
