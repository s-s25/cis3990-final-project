import Foundation
import Testing
@testable import FormCoachCore

private func emptyPose(visibility: Float = 1) -> [PoseLandmark] {
    Array(repeating: PoseLandmark(x: 0.5, y: 0.5, z: 0, visibility: visibility), count: PoseFrame.landmarkCount)
}

private func set(_ joint: Joint, _ x: Float, _ y: Float, in landmarks: inout [PoseLandmark]) {
    landmarks[joint.rawValue].x = x
    landmarks[joint.rawValue].y = y
}

/// Runs a triangle wave of `reps` reps through the segmenter at 30 Hz.
private func runReps(
    reps: Int,
    rest: Double,
    bottom: Double,
    config: RepSignalConfig,
    repSeconds: Double = 2,
    restSeconds: Double = 1
) -> [RepRecord] {
    var segmenter = RepSegmenter(config: config)
    var completed: [RepRecord] = []
    var t = 0.0
    let step = 1.0 / 30

    func feed(_ value: Double) {
        if let rep = segmenter.process(signal: value, ptsMs: Int64(t * 1000)).completedRep {
            completed.append(rep)
        }
        t += step
    }

    for _ in 0..<Int(restSeconds * 30) { feed(rest) }
    for _ in 0..<reps {
        let frames = Int(repSeconds * 30)
        for i in 0..<frames {
            let phase = Double(i) / Double(frames - 1)
            let depth = phase < 0.5 ? phase * 2 : (1 - phase) * 2
            feed(rest + (bottom - rest) * depth)
        }
        for _ in 0..<Int(restSeconds * 30) { feed(rest) }
    }
    return completed
}

@Suite struct GeometryTests {
    @Test func rightAngle() throws {
        let angle = try #require(Geometry.angle(Point3(x: 1, y: 0), at: Point3(x: 0, y: 0), Point3(x: 0, y: 1)))
        #expect(abs(angle - 90) < 1e-6)
    }

    @Test func straightLine() throws {
        let angle = try #require(Geometry.angle(Point3(x: -1, y: 0), at: Point3(x: 0, y: 0), Point3(x: 1, y: 0)))
        #expect(abs(angle - 180) < 1e-6)
    }

    @Test func zeroLengthLimbHasNoAngle() {
        #expect(Geometry.angle(Point3(x: 0, y: 0), at: Point3(x: 0, y: 0), Point3(x: 1, y: 0)) == nil)
    }
}

@Suite struct OneEuroFilterTests {
    @Test func constantInputIsUnchanged() {
        var filter = OneEuroFilter()
        var output = 0.0
        for i in 0..<30 { output = filter.filter(0.42, at: Double(i) / 30) }
        #expect(abs(output - 0.42) < 1e-9)
    }

    @Test func reducesJitter() {
        var filter = OneEuroFilter()
        var rawRange = 0.0
        var outputs: [Double] = []
        for i in 0..<120 {
            let raw = 0.5 + (i.isMultiple(of: 2) ? 0.005 : -0.005)
            rawRange = max(rawRange, abs(raw - 0.5))
            outputs.append(filter.filter(raw, at: Double(i) / 30))
        }
        let settled = outputs.suffix(60)
        let range = settled.max()! - settled.min()!
        #expect(range < 0.01 * 0.6)
    }

    @Test func tracksFastMotionCloserThanSlowCutoff() {
        var filter = OneEuroFilter()
        var output = 0.0
        for i in 0..<15 { output = filter.filter(Double(i) * 0.05, at: Double(i) / 30) }
        #expect(abs(output - 14 * 0.05) < 0.1)
    }

    @Test func repeatedTimestampDoesNotCrash() {
        var filter = OneEuroFilter()
        _ = filter.filter(1, at: 1)
        #expect(filter.filter(5, at: 1) == 1)
    }

    @Test func smootherHandlesEveryLandmark() {
        var smoother = PoseSmoother()
        let frame = PoseFrame(landmarks: emptyPose(), world: emptyPose())
        let output = smoother.smooth(frame, at: 0)
        #expect(output.landmarks.count == PoseFrame.landmarkCount)
        #expect(output.world.count == PoseFrame.landmarkCount)
    }
}

@Suite struct RepSegmenterTests {
    private let squatSide = RepSignalConfig.standard(exercise: .squat, view: .side)
    private let situpFront = RepSignalConfig.standard(exercise: .situp, view: .front)

    @Test func countsFullDepthReps() {
        let reps = runReps(reps: 10, rest: 170, bottom: 90, config: squatSide)
        #expect(reps.count == 10)
        #expect(reps.map(\.index) == Array(0..<10))
    }

    @Test func shallowRepsStillCount() {
        // About 40% of a full squat: bad form, but still a rep.
        let reps = runReps(reps: 8, rest: 170, bottom: 130, config: squatSide)
        #expect(reps.count == 8)
    }

    @Test func smallWigglesDoNotCount() {
        let reps = runReps(reps: 8, rest: 170, bottom: 162, config: squatSide)
        #expect(reps.isEmpty)
    }

    @Test func aDipThatStopsShortOfBottomDoesNotCount() {
        // Clears leaveRest (20 degrees) but not reachBottom (36 degrees).
        let reps = runReps(reps: 5, rest: 170, bottom: 145, config: squatSide)
        #expect(reps.isEmpty)
    }

    @Test func tooFastMotionIsRejected() {
        let reps = runReps(reps: 5, rest: 170, bottom: 90, config: squatSide, repSeconds: 0.3)
        #expect(reps.isEmpty)
    }

    @Test func increasingSignalsCount() {
        let reps = runReps(reps: 6, rest: 0.4, bottom: 1.3, config: situpFront)
        #expect(reps.count == 6)
    }

    @Test func boundariesAreOrderedAndNearTheMotion() throws {
        let reps = runReps(reps: 1, rest: 170, bottom: 90, config: squatSide)
        let rep = try #require(reps.first)
        #expect(rep.startPtsMs < rep.bottomPtsMs)
        #expect(rep.bottomPtsMs < rep.endPtsMs)
        // The rep starts at 1.0 s and reaches the bottom at about 2.0 s.
        #expect(abs(rep.startPtsMs - 1000) < 300)
        #expect(abs(rep.bottomPtsMs - 2000) < 100)
    }

    @Test func aStartingOffsetIsLearned() {
        let tall = runReps(reps: 4, rest: 155, bottom: 80, config: squatSide)
        #expect(tall.count == 4)
    }

    @Test func aLongTrackingLossAbandonsTheRep() {
        var segmenter = RepSegmenter(config: squatSide)
        var t: Int64 = 0
        for _ in 0..<30 { _ = segmenter.process(signal: 170, ptsMs: t); t += 33 }
        for angle in stride(from: 170.0, through: 100, by: -5) { _ = segmenter.process(signal: angle, ptsMs: t); t += 33 }
        #expect(segmenter.phase == .bottom)
        for _ in 0..<40 { _ = segmenter.process(signal: nil, ptsMs: t); t += 33 }
        #expect(segmenter.phase == .rest)
        #expect(segmenter.repCount == 0)
    }

    @Test func aShortTrackingLossKeepsTheRep() {
        var segmenter = RepSegmenter(config: squatSide)
        var t: Int64 = 0
        for _ in 0..<30 { _ = segmenter.process(signal: 170, ptsMs: t); t += 33 }
        for angle in stride(from: 170.0, through: 100, by: -5) { _ = segmenter.process(signal: angle, ptsMs: t); t += 33 }
        for _ in 0..<5 { _ = segmenter.process(signal: nil, ptsMs: t); t += 33 }
        for angle in stride(from: 100.0, through: 170, by: 5) { _ = segmenter.process(signal: angle, ptsMs: t); t += 33 }
        #expect(segmenter.repCount == 1)
    }

    /// Feeds a constant, then a linear ramp, at 30 Hz.
    private func feed(_ segmenter: inout RepSegmenter, _ t: inout Int64, from: Double, to: Double, seconds: Double) {
        let frames = max(Int(seconds * 30), 1)
        for i in 0..<frames {
            let value = from + (to - from) * Double(i + 1) / Double(frames)
            _ = segmenter.process(signal: value, ptsMs: t)
            t += 33
        }
    }

    @Test func repsWithoutAFullLockoutCountSeparately() {
        // Each rep stops 20 degrees short of standing, which is past returnToRest.
        var segmenter = RepSegmenter(config: squatSide)
        var t: Int64 = 0
        feed(&segmenter, &t, from: 170, to: 170, seconds: 1)
        feed(&segmenter, &t, from: 170, to: 90, seconds: 1)
        for _ in 0..<4 {
            feed(&segmenter, &t, from: 90, to: 150, seconds: 1)
            feed(&segmenter, &t, from: 150, to: 90, seconds: 1)
        }
        feed(&segmenter, &t, from: 90, to: 170, seconds: 1)
        feed(&segmenter, &t, from: 170, to: 170, seconds: 1)
        #expect(segmenter.repCount == 5)
    }

    @Test func aWrongStartPositionIsRelearnedOnTheNextRep() {
        // Turning side-on narrows the shoulders and briefly inflates a front-view signal.
        let squatFront = RepSignalConfig.standard(exercise: .squat, view: .front)
        var segmenter = RepSegmenter(config: squatFront)
        var t: Int64 = 0
        feed(&segmenter, &t, from: 2.3, to: 2.3, seconds: 1)
        feed(&segmenter, &t, from: 4.5, to: 4.5, seconds: 0.3)
        feed(&segmenter, &t, from: 2.3, to: 2.3, seconds: 2)
        for _ in 0..<4 {
            feed(&segmenter, &t, from: 2.3, to: 1.4, seconds: 1)
            feed(&segmenter, &t, from: 1.4, to: 2.3, seconds: 1)
            feed(&segmenter, &t, from: 2.3, to: 2.3, seconds: 1)
        }
        #expect(segmenter.repCount == 4)
        #expect(segmenter.phase == .rest)
    }

    @Test func aRepThatNeverEndsIsAbandoned() {
        let squatFront = RepSignalConfig.standard(exercise: .squat, view: .front)
        var segmenter = RepSegmenter(config: squatFront)
        var t: Int64 = 0
        feed(&segmenter, &t, from: 2.3, to: 2.3, seconds: 1)
        feed(&segmenter, &t, from: 4.5, to: 4.5, seconds: 0.3)
        feed(&segmenter, &t, from: 2.3, to: 2.3, seconds: 20)
        #expect(segmenter.phase == .rest)
        #expect(segmenter.repCount == 0)
        for _ in 0..<3 {
            feed(&segmenter, &t, from: 2.3, to: 1.4, seconds: 1)
            feed(&segmenter, &t, from: 1.4, to: 2.3, seconds: 1)
            feed(&segmenter, &t, from: 2.3, to: 2.3, seconds: 1)
        }
        #expect(segmenter.repCount == 3)
    }

    @Test func resetClearsCount() {
        var segmenter = RepSegmenter(config: squatSide)
        var t: Int64 = 0
        for angle in stride(from: 170.0, through: 90, by: -3) { _ = segmenter.process(signal: angle, ptsMs: t); t += 33 }
        for angle in stride(from: 90.0, through: 170, by: 3) { _ = segmenter.process(signal: angle, ptsMs: t); t += 33 }
        #expect(segmenter.repCount == 1)
        segmenter.reset()
        #expect(segmenter.repCount == 0)
        #expect(segmenter.phase == .rest)
    }
}

@Suite struct RepSignalTests {
    @Test func sideSquatMeasuresKneeAngle() throws {
        var landmarks = emptyPose()
        set(.leftHip, 0.5, 0.3, in: &landmarks)
        set(.leftKnee, 0.5, 0.5, in: &landmarks)
        set(.leftAnkle, 0.7, 0.5, in: &landmarks)
        for joint in [Joint.rightHip, .rightKnee, .rightAnkle] {
            landmarks[joint.rawValue].visibility = 0.1
        }
        var extractor = RepSignalExtractor(
            config: .standard(exercise: .squat, view: .side),
            imageAspect: 1
        )
        let measured = extractor.value(for: PoseFrame(landmarks: landmarks, world: landmarks))
        let value = try #require(measured)
        #expect(abs(value - 90) < 1e-3)
    }

    @Test func aspectRatioCorrectsNormalizedCoordinates() throws {
        var landmarks = emptyPose()
        // In a 2:1 image, 0.1 in x spans the same pixels as 0.2 in y, which makes a 45-degree line.
        set(.leftHip, 0.5, 0.3, in: &landmarks)
        set(.leftKnee, 0.5, 0.5, in: &landmarks)
        set(.leftAnkle, 0.6, 0.3, in: &landmarks)
        for joint in [Joint.rightHip, .rightKnee, .rightAnkle] {
            landmarks[joint.rawValue].visibility = 0.1
        }
        var extractor = RepSignalExtractor(
            config: .standard(exercise: .squat, view: .side),
            imageAspect: 2
        )
        let measured = extractor.value(for: PoseFrame(landmarks: landmarks, world: landmarks))
        let value = try #require(measured)
        #expect(abs(value - 45) < 1e-3)
    }

    @Test func lowVisibilityYieldsNoSignal() {
        let landmarks = emptyPose(visibility: 0.2)
        var extractor = RepSignalExtractor(
            config: .standard(exercise: .squat, view: .side),
            imageAspect: 1
        )
        let measured = extractor.value(for: PoseFrame(landmarks: landmarks, world: landmarks))
        #expect(measured == nil)
    }

    @Test func frontSquatIsScaledByShoulderWidth() throws {
        var landmarks = emptyPose()
        set(.leftShoulder, 0.4, 0.2, in: &landmarks)
        set(.rightShoulder, 0.6, 0.2, in: &landmarks)
        set(.leftHip, 0.45, 0.5, in: &landmarks)
        set(.rightHip, 0.55, 0.5, in: &landmarks)
        set(.leftAnkle, 0.45, 0.9, in: &landmarks)
        set(.rightAnkle, 0.55, 0.9, in: &landmarks)
        var extractor = RepSignalExtractor(
            config: .standard(exercise: .squat, view: .front),
            imageAspect: 1
        )
        let measured = extractor.value(for: PoseFrame(landmarks: landmarks, world: landmarks))
        let value = try #require(measured)
        #expect(abs(value - 2) < 1e-3)
    }

    @Test func frontPushupMeasuresTheElbowsSoHiddenHandsDontMatter() throws {
        var landmarks = emptyPose()
        set(.leftShoulder, 0.4, 0.4, in: &landmarks)
        set(.rightShoulder, 0.6, 0.4, in: &landmarks)
        set(.leftElbow, 0.38, 0.5, in: &landmarks)
        set(.rightElbow, 0.62, 0.5, in: &landmarks)
        for joint in [Joint.leftWrist, .rightWrist] {
            landmarks[joint.rawValue].visibility = 0.1
        }
        var extractor = RepSignalExtractor(config: .standard(exercise: .pushup, view: .front), imageAspect: 1)
        let measured = extractor.value(for: PoseFrame(landmarks: landmarks, world: landmarks))
        let value = try #require(measured)
        #expect(abs(value - 0.5) < 1e-3)
    }

    @Test func frontSquatUsesTheVisibleSideWhenTheCameraIsTurned() throws {
        var landmarks = emptyPose()
        set(.leftShoulder, 0.42, 0.2, in: &landmarks)
        set(.rightShoulder, 0.58, 0.2, in: &landmarks)
        set(.leftHip, 0.45, 0.5, in: &landmarks)
        set(.leftAnkle, 0.45, 0.82, in: &landmarks)
        for joint in [Joint.rightHip, .rightAnkle] {
            landmarks[joint.rawValue].visibility = 0.1
        }
        var extractor = RepSignalExtractor(config: .standard(exercise: .squat, view: .front), imageAspect: 1)
        let measured = extractor.value(for: PoseFrame(landmarks: landmarks, world: landmarks))
        let value = try #require(measured)
        #expect(abs(value - 2) < 1e-3)
    }

    @Test func frontSquatIgnoresOneSidedFramesWhenTurnedSideOn() {
        // Walking past side-on: shoulders 0.06 apart over a 0.3 torso, and the far leg hidden.
        var landmarks = emptyPose()
        set(.leftShoulder, 0.47, 0.2, in: &landmarks)
        set(.rightShoulder, 0.53, 0.2, in: &landmarks)
        set(.leftHip, 0.5, 0.5, in: &landmarks)
        set(.leftAnkle, 0.5, 0.9, in: &landmarks)
        for joint in [Joint.rightHip, .rightAnkle] {
            landmarks[joint.rawValue].visibility = 0.1
        }
        var extractor = RepSignalExtractor(config: .standard(exercise: .squat, view: .front), imageAspect: 1)
        #expect(extractor.value(for: PoseFrame(landmarks: landmarks, world: landmarks)) == nil)
    }

    /// Side-view sit-up pose on the left side, torso raised `degrees` off the floor, knees bent up.
    private func situpPose(degrees: Double, kneeVisible: Bool = true) -> [PoseLandmark] {
        var landmarks = emptyPose()
        let radians = degrees * .pi / 180
        set(.leftHip, 0.5, 0.8, in: &landmarks)
        set(.leftShoulder, 0.5 - Float(0.2 * cos(radians)), 0.8 - Float(0.2 * sin(radians)), in: &landmarks)
        set(.leftKnee, 0.65, 0.65, in: &landmarks)
        if !kneeVisible {
            landmarks[Joint.leftKnee.rawValue].visibility = 0.1
        }
        for joint in [Joint.rightShoulder, .rightHip, .rightKnee] {
            landmarks[joint.rawValue].visibility = 0.1
        }
        return landmarks
    }

    @Test func sideSitupFollowsTheTorsoRiseEvenWithTheKneeHidden() throws {
        var extractor = RepSignalExtractor(config: .standard(exercise: .situp, view: .side), imageAspect: 1)
        for (degrees, kneeVisible) in [(10.0, true), (70.0, false)] {
            let landmarks = situpPose(degrees: degrees, kneeVisible: kneeVisible)
            let measured = extractor.value(for: PoseFrame(landmarks: landmarks, world: landmarks))
            let value = try #require(measured)
            #expect(abs(value - degrees) < 1e-3)
        }
    }

    @Test func sittingUpThenStandingIsNotASitup() {
        // Lying, sitting up, then standing: the torso never returns to the floor, so no rep ends.
        var segmenter = RepSegmenter(config: .standard(exercise: .situp, view: .side))
        var extractor = RepSignalExtractor(config: .standard(exercise: .situp, view: .side), imageAspect: 1)
        let path = Array(repeating: 5.0, count: 30) + stride(from: 5.0, through: 85, by: 4).map { $0 }
            + Array(repeating: 88.0, count: 60)
        var completed = 0
        for (i, degrees) in path.enumerated() {
            let landmarks = situpPose(degrees: degrees)
            let value = extractor.value(for: PoseFrame(landmarks: landmarks, world: landmarks))
            if segmenter.process(signal: value, ptsMs: Int64(i) * 33).completedRep != nil { completed += 1 }
        }
        #expect(completed == 0)
    }

    @Test func frontSitupNeedsTheKneesUp() {
        var landmarks = emptyPose()
        set(.leftShoulder, 0.4, 0.3, in: &landmarks)
        set(.rightShoulder, 0.6, 0.3, in: &landmarks)
        set(.leftHip, 0.45, 0.6, in: &landmarks)
        set(.rightHip, 0.55, 0.6, in: &landmarks)
        var extractor = RepSignalExtractor(config: .standard(exercise: .situp, view: .front), imageAspect: 1)
        for (kneeY, expected) in [(Float(0.4), true), (Float(0.8), false)] {
            set(.leftKnee, 0.45, kneeY, in: &landmarks)
            set(.rightKnee, 0.55, kneeY, in: &landmarks)
            let measured = extractor.value(for: PoseFrame(landmarks: landmarks, world: landmarks))
            #expect((measured != nil) == expected)
        }
    }

    /// Side-view push-up pose with the left arm bent to 90 degrees; `standing` turns the torso upright.
    private func pushupPose(standing: Bool) -> [PoseLandmark] {
        var landmarks = emptyPose()
        set(.leftShoulder, 0.3, 0.5, in: &landmarks)
        if standing {
            set(.leftHip, 0.3, 0.8, in: &landmarks)
        } else {
            set(.leftHip, 0.6, 0.52, in: &landmarks)
        }
        set(.leftElbow, 0.3, 0.6, in: &landmarks)
        set(.leftWrist, 0.4, 0.6, in: &landmarks)
        for joint in [Joint.rightShoulder, .rightElbow, .rightWrist, .rightHip] {
            landmarks[joint.rawValue].visibility = 0.1
        }
        return landmarks
    }

    @Test func sidePushupMeasuresElbowAngleInThePlank() throws {
        let landmarks = pushupPose(standing: false)
        var extractor = RepSignalExtractor(config: .standard(exercise: .pushup, view: .side), imageAspect: 1)
        let measured = extractor.value(for: PoseFrame(landmarks: landmarks, world: landmarks))
        let value = try #require(measured)
        #expect(abs(value - 90) < 1e-3)
    }

    @Test func sidePushupHasNoSignalWhileUpright() {
        // Bending the arms while standing or kneeling is how the app used to count getting into position.
        let landmarks = pushupPose(standing: true)
        var extractor = RepSignalExtractor(config: .standard(exercise: .pushup, view: .side), imageAspect: 1)
        #expect(extractor.value(for: PoseFrame(landmarks: landmarks, world: landmarks)) == nil)
    }

    @Test func everyExerciseAndViewHasAPositiveSpan() {
        for exercise in Exercise.allCases {
            for view in CameraView.allCases {
                for variant in FrontSignalVariant.allCases {
                    #expect(RepSignalConfig.standard(exercise: exercise, view: view, variant: variant).span > 0)
                }
            }
        }
    }
}

@Suite struct FormErrorTests {
    @Test func everyExerciseHasUniquePriorities() {
        for exercise in Exercise.allCases {
            let priorities = FormError.errors(for: exercise).map(\.priority)
            #expect(Set(priorities).count == priorities.count)
            #expect(priorities == priorities.sorted())
        }
    }

    @Test func taxonomyHasElevenErrors() {
        #expect(FormError.allCases.count == 11)
    }
}

@Suite struct SetRecordTests {
    private func sample() -> SetRecord {
        let config = RepSignalConfig.standard(exercise: .squat, view: .front)
        return SetRecord(
            setId: "abc",
            participantId: "P03",
            exercise: .squat,
            view: .front,
            intent: .deliberate,
            intendedErrors: [.squatKneeValgus],
            capture: .init(camera: "front", orientation: "portrait", rotationAngle: 90, width: 720, height: 1280, fps: 30),
            pose: .init(model: "full", delegate: "gpu", mediapipeVersion: "1.2.2"),
            device: .init(model: "iPhone17,3", os: "26.6.1"),
            appBuild: "1.0 (1)",
            startedAt: Date(timeIntervalSince1970: 1_800_000_000),
            hasVideo: true,
            feedbackEnabled: false,
            frames: [
                .init(ptsMs: 0, landmarks: emptyPose(), world: emptyPose()),
                .init(ptsMs: 33, landmarks: nil, world: nil),
            ],
            reps: [RepRecord(index: 0, startPtsMs: 0, bottomPtsMs: 500, endPtsMs: 1000)],
            assessments: [RepAssessment(
                repIndex: 0,
                verdicts: [.squatKneeValgus: .present, .squatForwardLean: .cantTell],
                cue: .squatKneeValgus
            )],
            segmenterConfig: .init(signal: config, thresholds: RepThresholds(), smoothing: .init()),
            ruleConfig: FormRuleThresholds(),
            runtimeSummary: .init(framesCaptured: 2, framesWithPose: 1, videoFramesDropped: 0, meanInferenceMs: 25, thermalPeak: "nominal")
        )
    }

    @Test func roundTrips() throws {
        let record = sample()
        #expect(try SetRecord.decode(from: record.encoded()) == record)
    }

    @Test func jsonMatchesTheDocumentedShape() throws {
        let object = try #require(JSONSerialization.jsonObject(with: sample().encoded()) as? [String: Any])
        #expect(object["schemaVersion"] as? Int == 2)
        #expect(object["exercise"] as? String == "squat")
        #expect(object["intendedErrors"] as? [String] == ["squat_knee_valgus"])
        let assessments = try #require(object["assessments"] as? [[String: Any]])
        let verdicts = try #require(assessments[0]["verdicts"] as? [String: String])
        #expect(verdicts == ["squat_knee_valgus": "present", "squat_forward_lean": "cant_tell"])
        #expect(assessments[0]["cue"] as? String == "squat_knee_valgus")
        #expect(assessments[0]["decisionLatencyMs"] is NSNull)
        let frames = try #require(object["frames"] as? [[String: Any]])
        let landmarks = try #require(frames[0]["landmarks"] as? [[Double]])
        #expect(landmarks.count == 33)
        #expect(landmarks[0].count == 5)
        #expect(frames[1]["landmarks"] is NSNull)
        #expect(frames[1]["world"] is NSNull)
    }

    @Test func summaryReadsAFullRecord() throws {
        let summary = try SetSummary.decode(from: sample().encoded())
        #expect(summary.participantId == "P03")
        #expect(summary.reps.count == 1)
        #expect(summary.hasVideo)
    }

    @Test func batteryAndThermalTimelineRoundTrip() throws {
        var record = sample()
        record.runtimeSummary.battery = .init(start: .init(level: 0.85, charging: false), end: .init(level: 0.8, charging: false))
        record.runtimeSummary.thermalTimeline = [.init(ptsMs: 0, state: "nominal"), .init(ptsMs: 600_000, state: "fair")]
        #expect(try SetRecord.decode(from: record.encoded()) == record)
        let object = try #require(JSONSerialization.jsonObject(with: record.encoded()) as? [String: Any])
        let runtime = try #require(object["runtimeSummary"] as? [String: Any])
        let battery = try #require(runtime["battery"] as? [String: [String: Any]])
        #expect(battery["start"]?["level"] as? Double == 0.85)
    }

    @Test func setsRecordedBeforeBatteryLoggingStillDecode() throws {
        let data = try sample().encoded()
        #expect(!String(decoding: data, as: UTF8.self).contains("battery"))
        #expect(try SetRecord.decode(from: data).runtimeSummary.battery == nil)
    }

    @Test func memoryFootprintRoundTripsAndOlderSetsDecode() throws {
        var record = sample()
        #expect(try SetRecord.decode(from: record.encoded()).runtimeSummary.memoryPeakMB == nil)
        record.runtimeSummary.memoryPeakMB = 212.5
        record.runtimeSummary.memoryMeanMB = 190.25
        #expect(try SetRecord.decode(from: record.encoded()) == record)
        let object = try #require(JSONSerialization.jsonObject(with: record.encoded()) as? [String: Any])
        let runtime = try #require(object["runtimeSummary"] as? [String: Any])
        #expect(runtime["memoryPeakMB"] as? Double == 212.5)
    }

    @Test func modelAssessmentsRoundTrip() throws {
        var record = sample()
        record.modelAssessments = [ModelAssessment(
            repIndex: 0,
            model: "FormCoach_squat_cnn_int8",
            probabilities: [.squatKneeValgus: 0.75, .squatForwardLean: 0.125],
            threshold: 0.5,
            latencyMs: 1.5
        )]
        record.feedbackSource = .model
        #expect(try SetRecord.decode(from: record.encoded()) == record)

        let object = try #require(JSONSerialization.jsonObject(with: record.encoded()) as? [String: Any])
        #expect(object["feedbackSource"] as? String == "model")
        let assessments = try #require(object["modelAssessments"] as? [[String: Any]])
        #expect(assessments[0]["repIndex"] as? Int == 0)
        #expect(assessments[0]["model"] as? String == "FormCoach_squat_cnn_int8")
        #expect(assessments[0]["probabilities"] as? [String: Double] == ["squat_knee_valgus": 0.75, "squat_forward_lean": 0.125])
        #expect(assessments[0]["threshold"] as? Double == 0.5)
        #expect(assessments[0]["latencyMs"] as? Double == 1.5)
    }

    @Test func setsRecordedBeforeTheModelStillDecode() throws {
        let data = try sample().encoded()
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.contains("modelAssessments"))
        #expect(!text.contains("feedbackSource"))
        let decoded = try SetRecord.decode(from: data)
        #expect(decoded.modelAssessments == nil)
        #expect(decoded.feedbackSource == nil)
    }
}
