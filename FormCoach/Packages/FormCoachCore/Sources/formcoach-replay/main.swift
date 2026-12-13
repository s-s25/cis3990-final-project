import CoreML
import Foundation
import FormCoachCore

// Re-runs recorded or simulated sets through the app's own smoothing, rep counter, and form rules, the same
// way `FramePipeline` does live, and saves the reps and rule verdicts the current code produces.
//
// Usage: swift run -c release formcoach-replay <sets-directory> [--out <directory>] [--model <directory>]
//            [--variant cnn_int8]
//
// Each set is `<setId>/<setId>.json`. Without `--out`, sets are rewritten in place. Front-view sets keep the
// front signal they were recorded with; everything else uses the current standard settings.
//
// With `--model`, the trained models in that directory, as `analysis/export_model.py export` writes them, also
// run on each rep through the app's own feature code and Core ML, and their results are saved as
// `modelAssessments`, so the app's predictions can be compared with Python's. The files used are
// `FormCoach_<exercise>_<variant>.mlpackage` and `FormCoach_<exercise>_<kind>.json`, where the kind is the
// variant's first word. Without `--model`, saved model results are dropped, since they belong to the old reps.

struct Options {
    var input: URL
    var output: URL?
    var models: URL?
    var variant = "cnn_int8"
}

func parseOptions() -> Options {
    var arguments = Array(CommandLine.arguments.dropFirst())
    func value(of flag: String) -> String? {
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
        let value = arguments[index + 1]
        arguments.removeSubrange(index...(index + 1))
        return value
    }
    let output = value(of: "--out").map { URL(fileURLWithPath: $0) }
    let models = value(of: "--model").map { URL(fileURLWithPath: $0) }
    let variant = value(of: "--variant") ?? "cnn_int8"
    guard let first = arguments.first else {
        let usage = "usage: formcoach-replay <sets-directory> [--out <directory>] [--model <directory>] [--variant cnn_int8]\n"
        FileHandle.standardError.write(Data(usage.utf8))
        exit(2)
    }
    return Options(input: URL(fileURLWithPath: first), output: output, models: models, variant: variant)
}

/// Runs a Core ML model the way the app's `CoreMLRunner` does. Kept separate because FormCoachCore stays free of
/// Core ML, and this tool can't use the app target's code.
final class ReplayModel: @unchecked Sendable {
    private let model: MLModel

    init(model: MLModel) {
        self.model = model
    }

    func predict(_ input: [Float], shape: [Int]) throws -> [Float] {
        let features = MLMultiArray(MLShapedArray<Float>(scalars: input, shape: shape))
        let provider = try MLDictionaryFeatureProvider(dictionary: ["features": MLFeatureValue(multiArray: features)])
        guard let probabilities = try model.prediction(from: provider).featureValue(for: "probabilities")?.multiArrayValue else {
            throw CocoaError(.coderValueNotFound)
        }
        let leading = [NSNumber](repeating: 0, count: max(probabilities.shape.count - 1, 0))
        let count = probabilities.shape.last?.intValue ?? 0
        return (0..<count).map { probabilities[leading + [NSNumber(value: $0)]].floatValue }
    }
}

/// The models in `directory` for each exercise that has one.
func loadClassifiers(from directory: URL, variant: String) async -> [Exercise: FormClassifier] {
    var classifiers: [Exercise: FormClassifier] = [:]
    let kind = variant.split(separator: "_").first.map(String.init) ?? variant
    for exercise in Exercise.allCases {
        let name = "FormCoach_\(exercise.rawValue)_\(variant)"
        let package = directory.appending(path: "\(name).mlpackage")
        let metadataURL = directory.appending(path: "FormCoach_\(exercise.rawValue)_\(kind).json")
        guard FileManager.default.fileExists(atPath: package.path) else { continue }
        do {
            let metadata = try JSONDecoder().decode(ClassifierMetadata.self, from: Data(contentsOf: metadataURL))
            let compiled = try await MLModel.compileModel(at: package)
            let runner = ReplayModel(model: try MLModel(contentsOf: compiled, configuration: MLModelConfiguration()))
            let classifier = try FormClassifier(name: name, metadata: metadata, exercise: exercise) { input, shape in
                try runner.predict(input, shape: shape)
            }
            try classifier.warmUp()
            classifiers[exercise] = classifier
            print("model \(name)")
        } catch {
            FileHandle.standardError.write(Data("\(name): \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }
    return classifiers
}

/// Mirrors `FramePipeline.handle`: smooth, remember, segment, and judge each completed rep.
func replay(_ record: SetRecord, classifier: FormClassifier?) throws -> SetRecord {
    let signal = RepSignalConfig.standard(
        exercise: record.exercise,
        view: record.view,
        variant: record.segmenterConfig.signal.variant
    )
    let aspect = Double(record.capture.width) / Double(max(record.capture.height, 1))
    var extractor = RepSignalExtractor(config: signal, imageAspect: aspect)
    let rules = FormRules(exercise: record.exercise, view: record.view, imageAspect: aspect)
    var segmenter = RepSegmenter(config: signal)
    var smoother = PoseSmoother()
    var recent: [PoseSample] = []
    var reps: [RepRecord] = []
    var assessments: [RepAssessment] = []
    var modelAssessments: [ModelAssessment] = []

    for frame in record.frames {
        var smoothed: PoseFrame?
        if let landmarks = frame.landmarks, let world = frame.world,
           landmarks.count == PoseFrame.landmarkCount, world.count == PoseFrame.landmarkCount {
            smoothed = smoother.smooth(PoseFrame(landmarks: landmarks, world: world), at: Double(frame.ptsMs) / 1000)
        }
        if let smoothed {
            recent.append(PoseSample(ptsMs: frame.ptsMs, pose: smoothed))
            let cutoff = frame.ptsMs - Int64((segmenter.thresholds.maxRepSeconds + 1) * 1000)
            if let keep = recent.firstIndex(where: { $0.ptsMs >= cutoff }), keep > 0 {
                recent.removeFirst(keep)
            }
        }
        let update = segmenter.process(signal: smoothed.flatMap { extractor.value(for: $0) }, ptsMs: frame.ptsMs)
        if var rep = update.completedRep {
            rep.source = "replay"
            reps.append(rep)
            assessments.append(rules.assess(rep: rep, samples: recent))
            // The set's raw frames, as the app's raw buffer holds them live.
            if let classifier, let result = try classifier.assess(
                rep: rep, frames: record.frames, width: record.capture.width, height: record.capture.height, view: record.view
            ) {
                modelAssessments.append(result)
            }
        }
    }

    var result = record
    result.reps = reps
    result.assessments = assessments
    result.modelAssessments = classifier == nil ? nil : modelAssessments
    result.segmenterConfig = SetRecord.SegmenterConfig(
        signal: signal, thresholds: segmenter.thresholds, smoothing: smoother.parameters
    )
    result.ruleConfig = FormRuleThresholds()
    return result
}

let options = parseOptions()
var classifiers: [Exercise: FormClassifier] = [:]
if let models = options.models {
    classifiers = await loadClassifiers(from: models, variant: options.variant)
}
let manager = FileManager.default
let setDirectories = (try? manager.contentsOfDirectory(at: options.input, includingPropertiesForKeys: nil))?
    .filter { manager.fileExists(atPath: $0.appending(path: "\($0.lastPathComponent).json").path) }
    .sorted { $0.lastPathComponent < $1.lastPathComponent } ?? []
if setDirectories.isEmpty {
    FileHandle.standardError.write(Data("no sets found in \(options.input.path)\n".utf8))
    exit(1)
}

var total = 0
var modelMs: [Double] = []
for directory in setDirectories {
    let name = directory.lastPathComponent
    let source = directory.appending(path: "\(name).json")
    do {
        let record = try SetRecord.decode(from: Data(contentsOf: source))
        let replayed = try replay(record, classifier: classifiers[record.exercise])
        modelMs += (replayed.modelAssessments ?? []).map { $0.latencyMs }
        var destination = source
        if let output = options.output {
            let folder = output.appending(path: name)
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            destination = folder.appending(path: "\(name).json")
        }
        try replayed.encoded().write(to: destination, options: .atomic)
        total += replayed.reps.count
        print("\(name.prefix(8))  \(record.exercise.rawValue)/\(record.view.rawValue)  reps \(record.reps.count) -> \(replayed.reps.count)")
    } catch {
        FileHandle.standardError.write(Data("\(name): \(error)\n".utf8))
    }
}
print("\(setDirectories.count) sets, \(total) reps")
if !modelMs.isEmpty {
    let sorted = modelMs.sorted()
    let median = sorted[sorted.count / 2]
    print(String(format: "model on %d reps: median %.2f ms, slowest %.2f ms (features and prediction)", sorted.count, median, sorted.last ?? 0))
}
