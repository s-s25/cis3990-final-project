import Foundation
import Testing
@testable import FormCoachCore

@Suite struct FormClassifierTests {
    private func metadata(exercise: Exercise = .squat, model: String = "cnn") -> ClassifierMetadata {
        ClassifierMetadata(
            exercise: exercise,
            errors: [.squatKneeValgus, .squatForwardLean, .squatHeelsLift, .squatInsufficientDepth],
            model: model,
            featureVersion: RepFeatures.version,
            framesPerRep: RepFeatures.framesPerRep,
            features: model == "cnn" ? RepFeatures.sequenceInputNames : RepFeatures.summaryInputNames,
            threshold: 0.5
        )
    }

    @Test func matchingMetadataHasNoProblems() {
        #expect(metadata().problems(for: .squat).isEmpty)
        #expect(metadata(model: "mlp").problems(for: .squat).isEmpty)
        #expect(metadata().inputShape == [1, 97, 32])
        #expect(metadata(model: "mlp").inputShape == [1, 125])
    }

    @Test func mismatchesAreFound() {
        var renamed = metadata()
        renamed.features[3] = "hip_r_3d"
        #expect(renamed.problems(for: .squat) == ["feature 3 is \"hip_r_3d\", but the app computes \"hip_r_2d\""])

        var short = metadata()
        short.features.removeLast()
        #expect(short.problems(for: .squat).count == 1)

        var old = metadata()
        old.featureVersion = 0
        old.framesPerRep = 16
        #expect(old.problems(for: .squat).count == 2)

        #expect(!metadata().problems(for: .pushup).isEmpty)
        #expect(throws: FormClassifierError.self) {
            try FormClassifier(name: "test", metadata: renamed, exercise: .squat) { _, _ in [] }
        }
    }

    @Test func metadataFromTheExporterDecodes() throws {
        let json = """
        {"exercise": "pushup", "errors": ["pushup_hips_sag", "pushup_hips_pike", "pushup_elbow_flare", "pushup_partial_rom"],
         "model": "cnn", "featureVersion": 1, "framesPerRep": 32, "features": [], "threshold": 0.5,
         "trainedOn": ["S01", "S02"], "reps": 1117}
        """
        let decoded = try JSONDecoder().decode(ClassifierMetadata.self, from: Data(json.utf8))
        #expect(decoded.exercise == .pushup)
        #expect(decoded.errors.first == .pushupHipsSag)
        #expect(decoded.trainedOn == ["S01", "S02"])
    }

    /// The metadata bundled with the app must describe the features this package computes.
    @Test(arguments: ["FormCoach_squat_cnn", "FormCoach_pushup_cnn"])
    func bundledMetadataMatchesTheseFeatures(name: String) throws {
        let models = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "FormCoach/Classifier/Models/\(name).json")
        let data = try Data(contentsOf: models)
        let decoded = try JSONDecoder().decode(ClassifierMetadata.self, from: data)
        #expect(decoded.problems(for: decoded.exercise) == [])
    }

    @Test func assessmentMapsOutputsToErrorsInOrder() throws {
        let fixture = try FeatureFixture.load()
        let shapes = ShapeLog()
        let classifier = try FormClassifier(name: "FormCoach_squat_cnn_int8", metadata: metadata(), exercise: .squat) { input, shape in
            shapes.record(shape, count: input.count)
            return [0.9, 0.2, 0.7, 0.5]
        }
        let assessment = try #require(try classifier.assess(
            rep: fixture.reps[1], frames: fixture.frames, width: 1280, height: 720, view: .front
        ))
        #expect(shapes.entries == [[1, 97, 32, 97 * 32]])
        #expect(assessment.repIndex == fixture.reps[1].index)
        #expect(assessment.model == "FormCoach_squat_cnn_int8")
        #expect(assessment.probabilities[.squatForwardLean] == 0.2)
        // At the threshold counts as present, like `>= 0.5` in train.py.
        #expect(assessment.errorsFound == [.squatKneeValgus, .squatHeelsLift, .squatInsufficientDepth])
        #expect(assessment.cue == .squatKneeValgus)
        #expect(assessment.latencyMs >= 0)
    }

    @Test func aWrongNumberOfOutputsIsAnError() throws {
        let fixture = try FeatureFixture.load()
        let classifier = try FormClassifier(name: "test", metadata: metadata(), exercise: .squat) { _, _ in [0.5] }
        #expect(throws: FormClassifierError.wrongOutputCount(model: "test", expected: 4, got: 1)) {
            try classifier.assess(rep: fixture.reps[0], frames: fixture.frames, width: 1280, height: 720, view: .front)
        }
    }

    /// A NaN would make the set file unwritable, since JSON has no NaN.
    @Test func aProbabilityThatIsNotANumberIsAnError() throws {
        let fixture = try FeatureFixture.load()
        let classifier = try FormClassifier(name: "test", metadata: metadata(), exercise: .squat) { _, _ in [0.5, .nan, 0.1, 0.2] }
        #expect(throws: FormClassifierError.notFinite(model: "test")) {
            try classifier.assess(rep: fixture.reps[0], frames: fixture.frames, width: 1280, height: 720, view: .front)
        }
    }
}

/// Records what the stand-in model was given.
private final class ShapeLog: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [[Int]] = []

    var entries: [[Int]] { lock.withLock { recorded } }

    func record(_ shape: [Int], count: Int) {
        lock.withLock { recorded.append(shape + [count]) }
    }
}
