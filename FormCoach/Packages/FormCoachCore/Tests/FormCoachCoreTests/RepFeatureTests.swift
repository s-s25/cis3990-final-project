import Foundation
import Testing
@testable import FormCoachCore

/// Python's model inputs for a simulated set, written by `analysis/feature_fixture.py`.
struct FeatureFixture: Decodable {
    struct Case: Decodable {
        struct Rep: Decodable {
            var repIndex: Int
            /// Features by frames, the view flag last.
            var sequence: [[Float]]
            var summary: [Float]
        }

        var name: String
        var width: Int
        var height: Int
        var view: CameraView
        var reps: [Rep]
    }

    var featureVersion: Int
    var framesPerRep: Int
    var frameFeatures: [String]
    var summaryFeatures: [String]
    var frames: [SetRecord.Frame]
    var reps: [RepRecord]
    var cases: [Case]

    static func load() throws -> FeatureFixture {
        let url = try #require(Bundle.module.url(forResource: "feature-fixture", withExtension: "json"))
        return try JSONDecoder().decode(FeatureFixture.self, from: Data(contentsOf: url))
    }
}

/// The largest gap between Swift's and Python's values, and where it is.
private struct Difference: CustomStringConvertible {
    var absolute = 0.0
    var relative = 0.0
    var at = ""

    mutating func compare(_ swift: [Float], _ python: [Float], names: [String], label: String) {
        for (index, (a, b)) in zip(swift, python).enumerated() {
            let gap = Double(abs(a - b))
            if gap > absolute {
                absolute = gap
                at = "\(label) \(names[index])"
            }
            relative = max(relative, gap / max(1, Double(abs(b))))
        }
    }

    var description: String {
        String(format: "largest difference %.2e (%.2e relative), at %@", absolute, relative, at)
    }
}

@Suite struct RepFeatureTests {
    /// Relative for values above 1, since angles are in degrees. Both sides start from the same float32 landmarks, so
    /// they agree to about one float32 step (1e-7); this leaves room for last-digit differences in `acos`.
    private static let tolerance = 1e-4

    @Test func namesMatchPython() throws {
        let fixture = try FeatureFixture.load()
        #expect(fixture.featureVersion == RepFeatures.version)
        #expect(fixture.framesPerRep == RepFeatures.framesPerRep)
        #expect(RepFeatures.frameNames == fixture.frameFeatures)
        #expect(RepFeatures.summaryNames == fixture.summaryFeatures)
        #expect(RepFeatures.frameNames.count == 96)
        #expect(RepFeatures.sequenceInputNames.last == "view_front")
    }

    /// The check that matters most: a model is useless if the app's features drift from the ones it was trained on.
    @Test func modelInputsMatchPython() throws {
        let fixture = try FeatureFixture.load()
        #expect(fixture.cases.count == 2)
        var sequenceDifference = Difference()
        var summaryDifference = Difference()
        let sequenceNames = RepFeatures.sequenceInputNames.flatMap { name in (0..<RepFeatures.framesPerRep).map { "\(name)[\($0)]" } }

        for testCase in fixture.cases {
            #expect(testCase.reps.count == fixture.reps.count)
            for expected in testCase.reps {
                let rep = try #require(fixture.reps.first { $0.index == expected.repIndex })
                let features = try #require(RepFeatures(rep: rep, frames: fixture.frames, width: testCase.width, height: testCase.height))
                let sequence = features.sequenceInput(view: testCase.view)
                let summary = features.summaryInput(view: testCase.view)
                let pythonSequence = expected.sequence.flatMap(\.self)
                try #require(sequence.count == pythonSequence.count)
                try #require(summary.count == expected.summary.count)
                #expect(sequence.allSatisfy { $0.isFinite })

                let label = "\(testCase.name), rep \(rep.index):"
                sequenceDifference.compare(sequence, pythonSequence, names: sequenceNames, label: label)
                summaryDifference.compare(summary, expected.summary, names: RepFeatures.summaryInputNames, label: label)
            }
        }
        print("Feature parity, sequence: \(sequenceDifference)")
        print("Feature parity, summary: \(summaryDifference)")
        #expect(sequenceDifference.relative < Self.tolerance, "\(sequenceDifference)")
        #expect(summaryDifference.relative < Self.tolerance, "\(summaryDifference)")
    }

    @Test func framesOutsideTheRepAreIgnored() throws {
        let fixture = try FeatureFixture.load()
        let rep = fixture.reps[0]
        let inside = fixture.frames.filter { $0.ptsMs >= rep.startPtsMs && $0.ptsMs <= rep.endPtsMs }
        #expect(inside.count < fixture.frames.count)
        let all = RepFeatures(rep: rep, frames: fixture.frames, width: 1280, height: 720)
        let trimmed = RepFeatures(rep: rep, frames: inside, width: 1280, height: 720)
        #expect(all == trimmed)
    }

    /// Live, the app passes host-clock times, about 1e8 ms; set files count from the start of the set.
    @Test func theClockOffsetDoesNotChangeTheFeatures() throws {
        let fixture = try FeatureFixture.load()
        let offset: Int64 = 123_456_789
        for rep in fixture.reps {
            var shifted = rep
            shifted.startPtsMs += offset
            shifted.bottomPtsMs += offset
            shifted.endPtsMs += offset
            let frames = fixture.frames.map { SetRecord.Frame(ptsMs: $0.ptsMs + offset, landmarks: $0.landmarks, world: $0.world) }
            let live = try #require(RepFeatures(rep: shifted, frames: frames, width: 1280, height: 720))
            let saved = try #require(RepFeatures(rep: rep, frames: fixture.frames, width: 1280, height: 720))
            let gaps = zip(live.sequenceInput(view: .front), saved.sequenceInput(view: .front)).map { abs($0 - $1) / max(1, abs($1)) }
            #expect(gaps.max() ?? 0 < 1e-6)
            #expect(live.summary == saved.summary)
        }
    }

    @Test func aRepWithNoPoseHasNoFeatures() {
        let frames = (0..<10).map { SetRecord.Frame(ptsMs: Int64($0 * 33), landmarks: nil, world: nil) }
        let rep = RepRecord(index: 0, startPtsMs: 0, bottomPtsMs: 150, endPtsMs: 297)
        #expect(RepFeatures(rep: rep, frames: frames, width: 720, height: 1280) == nil)
    }

    @Test func gapsAreFilledByFrameNumberAndHeldAtTheEnds() {
        var rows: [[Float]] = [[.nan, 1, .nan], [2, .nan, .nan], [.nan, .nan, .nan], [8, 7, .nan], [.nan, 7, .nan]]
        RepFeatures.fillGaps(&rows)
        #expect(rows.map { $0[0] } == [2, 2, 5, 8, 8])
        #expect(rows.map { $0[1] } == [1, 3, 5, 7, 7])
        // Never known in the rep.
        #expect(rows.map { $0[2] } == [0, 0, 0, 0, 0])
    }

    @Test func interpolationMatchesNumPy() {
        let xs = [0.0, 10, 30]
        let ys = [1.0, 2, 4]
        #expect(RepFeatures.interpolate(-5, xs, ys) == 1)
        #expect(RepFeatures.interpolate(0, xs, ys) == 1)
        #expect(RepFeatures.interpolate(5, xs, ys) == 1.5)
        #expect(RepFeatures.interpolate(10, xs, ys) == 2)
        #expect(RepFeatures.interpolate(20, xs, ys) == 3)
        #expect(RepFeatures.interpolate(30, xs, ys) == 4)
        #expect(RepFeatures.interpolate(31, xs, ys) == 4)
        #expect(RepFeatures.interpolate(7, [3], [9]) == 9)
    }

    @Test func sequenceInputIsFeaturesByFramesWithTheViewFlagLast() {
        let frameCount = RepFeatures.frameNames.count
        let sequence = (0..<RepFeatures.framesPerRep).map { frame in
            (0..<frameCount).map { Float($0 * 100 + frame) }
        }
        let features = RepFeatures(sequence: sequence, summary: [], trackedFraction: 1)
        let front = features.sequenceInput(view: .front)
        #expect(front.count == RepFeatures.sequenceInputNames.count * RepFeatures.framesPerRep)
        // Feature 2, frame 5.
        #expect(front[2 * RepFeatures.framesPerRep + 5] == 205)
        #expect(front.suffix(RepFeatures.framesPerRep).allSatisfy { $0 == 1 })
        #expect(features.sequenceInput(view: .side).suffix(RepFeatures.framesPerRep).allSatisfy { $0 == 0 })
        #expect(features.summaryInput(view: .front) == [1])
    }
}
