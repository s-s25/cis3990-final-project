import Foundation
import Testing
@testable import FormCoachCore

@Suite struct SetRecapTests {
    /// A set with one rep per entry of `rules`, each 2 s long and 1 s apart, and frames up to `lastFrameMs`.
    private func record(
        exercise: Exercise = .squat,
        rules: [[FormError: ErrorVerdict]?],
        model: [[FormError: Float]?]? = nil,
        source: FeedbackSource? = nil,
        lastFrameMs: Int64 = 9_000
    ) -> SetRecord {
        let reps = rules.indices.map { index in
            let start = Int64(index) * 3_000
            return RepRecord(index: index, startPtsMs: start, bottomPtsMs: start + 1_000, endPtsMs: start + 2_000)
        }
        let assessments = rules.enumerated().compactMap { index, verdicts in
            verdicts.map { RepAssessment(repIndex: index, verdicts: $0, cue: nil) }
        }
        let modelAssessments = model.map { perRep in
            perRep.enumerated().compactMap { index, probabilities in
                probabilities.map {
                    ModelAssessment(repIndex: index, model: "test", probabilities: $0, threshold: 0.5, latencyMs: 1)
                }
            }
        }
        return SetRecord(
            setId: "set",
            participantId: "T01",
            exercise: exercise,
            view: .front,
            intent: .natural,
            intendedErrors: [],
            capture: .init(camera: "front", orientation: "portrait", rotationAngle: 90, width: 720, height: 1280, fps: 30),
            pose: .init(model: "full", delegate: "gpu", mediapipeVersion: "test"),
            device: .init(model: "test", os: "26.0"),
            appBuild: "1.0 (1)",
            startedAt: Date(timeIntervalSince1970: 1_800_000_000),
            hasVideo: false,
            feedbackEnabled: true,
            frames: [.init(ptsMs: 0, landmarks: nil, world: nil), .init(ptsMs: lastFrameMs, landmarks: nil, world: nil)],
            reps: reps,
            assessments: assessments,
            segmenterConfig: .init(signal: .standard(exercise: exercise, view: .front), thresholds: RepThresholds(), smoothing: .init()),
            ruleConfig: FormRuleThresholds(),
            runtimeSummary: .init(framesCaptured: 2, framesWithPose: 0, videoFramesDropped: 0, meanInferenceMs: 20, thermalPeak: "nominal"),
            modelAssessments: modelAssessments,
            feedbackSource: source
        )
    }

    private let clean: [FormError: ErrorVerdict] = [
        .squatKneeValgus: .absent, .squatForwardLean: .cantTell, .squatHeelsLift: .cantTell, .squatInsufficientDepth: .absent,
    ]

    private func flagged(_ errors: FormError...) -> [FormError: ErrorVerdict] {
        var verdicts = clean
        for error in errors {
            verdicts[error] = .present
        }
        return verdicts
    }

    @Test func aSetWithNoRepsHasNoIssues() {
        let recap = SetRecap(record: record(rules: [], lastFrameMs: 12_500))
        #expect(recap.reps.isEmpty)
        #expect(recap.issues.isEmpty)
        #expect(recap.mostCommon == nil)
        #expect(recap.cleanReps == 0)
        #expect(recap.uncheckedReps == 0)
        #expect(recap.seconds == 12.5)
    }

    @Test func aSetWithNoFramesLastsZeroSeconds() {
        var empty = record(rules: [])
        empty.frames = []
        #expect(SetRecap(record: empty).seconds == 0)
    }

    @Test func errorsAreCountedOncePerRepAndTheMostCommonIsFirst() throws {
        let recap = SetRecap(record: record(rules: [
            flagged(.squatKneeValgus, .squatInsufficientDepth),
            flagged(.squatInsufficientDepth),
            clean,
        ]))
        #expect(recap.issues == [
            SetRecap.Issue(error: .squatInsufficientDepth, reps: 2),
            SetRecap.Issue(error: .squatKneeValgus, reps: 1),
        ])
        let most = try #require(recap.mostCommon)
        #expect(most.error == .squatInsufficientDepth)
        #expect(most.tip == FormError.squatInsufficientDepth.tip)
        #expect(recap.cleanReps == 1)
        #expect(recap.reps[0].errors == [.squatKneeValgus, .squatInsufficientDepth])
        #expect(recap.reps[2].errors == [])
    }

    @Test func aTieGoesToTheHigherPriorityError() {
        let recap = SetRecap(record: record(rules: [flagged(.squatInsufficientDepth), flagged(.squatKneeValgus)]))
        #expect(recap.mostCommon?.error == .squatKneeValgus)
    }

    @Test func aSetWithOnlyCleanRepsHasNoMostCommonIssue() {
        let recap = SetRecap(record: record(rules: [clean, clean]))
        #expect(recap.mostCommon == nil)
        #expect(recap.cleanReps == 2)
    }

    @Test func aRepTheRulesCouldNotJudgeIsUncheckedNotClean() {
        let cantTell = clean.mapValues { _ in ErrorVerdict.cantTell }
        // The second rep has no assessment at all.
        let recap = SetRecap(record: record(rules: [cantTell, nil, clean]))
        #expect(recap.reps[0].rules == nil)
        #expect(recap.reps[1].rules == nil)
        #expect(recap.uncheckedReps == 2)
        #expect(recap.cleanReps == 1)
        #expect(recap.mostCommon == nil)
    }

    @Test func theModelDrivesTheHeadlineWhenItGaveTheCues() {
        let recap = SetRecap(record: record(
            exercise: .pushup,
            rules: [[.pushupPartialROM: .present], [.pushupPartialROM: .present]],
            // The model didn't run on the second rep, so that rep falls back to the rules.
            model: [[.pushupHipsSag: 0.9, .pushupPartialROM: 0.1], nil],
            source: .model
        ))
        #expect(recap.source == .model)
        #expect(recap.reps[0].source == .model)
        #expect(recap.reps[0].errors == [.pushupHipsSag])
        #expect(recap.reps[0].rules == [.pushupPartialROM])
        #expect(recap.reps[1].source == .rules)
        #expect(recap.reps[1].model == nil)
        #expect(recap.issues == [
            SetRecap.Issue(error: .pushupHipsSag, reps: 1),
            SetRecap.Issue(error: .pushupPartialROM, reps: 1),
        ])
    }

    @Test func theRulesDriveTheHeadlineButTheModelIsStillListed() {
        let recap = SetRecap(record: record(rules: [clean], model: [[.squatKneeValgus: 0.8]], source: .rules))
        #expect(recap.reps[0].errors == [])
        #expect(recap.reps[0].model == [.squatKneeValgus])
        #expect(recap.mostCommon == nil)
    }

    @Test func setsSavedBeforeTheModelUseTheRules() throws {
        let saved = try record(rules: [flagged(.squatKneeValgus)]).encoded()
        let recap = SetRecap(record: try SetRecord.decode(from: saved))
        #expect(recap.source == .rules)
        #expect(recap.reps[0].model == nil)
        #expect(recap.mostCommon?.error == .squatKneeValgus)
    }

    @Test func repTimesComeFromTheRepBoundaries() {
        let recap = SetRecap(record: record(rules: [clean, clean]))
        #expect(recap.reps.map(\.seconds) == [2, 2])
        #expect(recap.reps.map(\.number) == [1, 2])
        #expect(recap.seconds == 9)
        #expect(recap.id == "set")
    }

    @Test func everyErrorHasItsOwnTip() {
        let tips = FormError.allCases.map(\.tip)
        #expect(Set(tips).count == FormError.allCases.count)
        for error in FormError.allCases {
            #expect(error.tip.hasSuffix("."))
            #expect(error.tip != error.spokenCue)
        }
    }
}
