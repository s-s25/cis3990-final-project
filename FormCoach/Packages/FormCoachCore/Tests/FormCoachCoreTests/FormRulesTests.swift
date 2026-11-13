import Foundation
import Testing
@testable import FormCoachCore

private func point(_ x: Double, _ y: Double, _ z: Double = 0) -> Point3 {
    Point3(x: x, y: y, z: z)
}

private func lerp(_ a: Point3, _ b: Point3, _ t: Double) -> Point3 {
    Point3(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t, z: a.z + (b.z - a.z) * t)
}

/// A 2-second rep at 30 Hz. Each closure gets the depth, 0 at the start and end and 1 at the bottom,
/// and returns the joints it moves; the rest stay at the center with the given visibility.
private func makeRep(
    visibility: Float = 1,
    image: (Double) -> [Joint: Point3],
    world: (Double) -> [Joint: Point3] = { _ in [:] }
) -> (RepRecord, [PoseSample]) {
    let frameCount = 61
    let samples = (0..<frameCount).map { i -> PoseSample in
        let phase = Double(i) / Double(frameCount - 1)
        let depth = phase < 0.5 ? phase * 2 : (1 - phase) * 2
        var landmarks = Array(repeating: PoseLandmark(x: 0.5, y: 0.5, z: 0, visibility: visibility), count: PoseFrame.landmarkCount)
        var worldLandmarks = Array(repeating: PoseLandmark(x: 0, y: 0, z: 0, visibility: visibility), count: PoseFrame.landmarkCount)
        for (joint, p) in image(depth) {
            landmarks[joint.rawValue].x = Float(p.x)
            landmarks[joint.rawValue].y = Float(p.y)
        }
        for (joint, p) in world(depth) {
            worldLandmarks[joint.rawValue] = PoseLandmark(x: Float(p.x), y: Float(p.y), z: Float(p.z), visibility: visibility)
        }
        return PoseSample(ptsMs: Int64(phase * 2000), pose: PoseFrame(landmarks: landmarks, world: worldLandmarks))
    }
    return (RepRecord(index: 0, startPtsMs: 0, bottomPtsMs: 1000, endPtsMs: 2000), samples)
}

private func assess(_ exercise: Exercise, _ view: CameraView, _ rep: (RepRecord, [PoseSample])) -> RepAssessment {
    FormRules(exercise: exercise, view: view, imageAspect: 1).assess(rep: rep.0, samples: rep.1)
}

@Suite struct SquatRuleTests {
    /// Side view, left side toward the camera. Image y points down.
    private func squat(bottomHip: Point3, leanDegrees: Double = 30, heelRise: Double = 0, visibility: Float = 1) -> (RepRecord, [PoseSample]) {
        makeRep(visibility: visibility) { depth in
            let hip = lerp(point(0.5, 0.45), bottomHip, depth)
            let lean = leanDegrees * depth * .pi / 180
            return [
                .leftShoulder: point(hip.x + 0.25 * sin(lean), hip.y - 0.25 * cos(lean)),
                .leftHip: hip,
                .leftKnee: lerp(point(0.5, 0.65), point(0.55, 0.65), depth),
                .leftAnkle: point(0.5, 0.85),
                .leftHeel: point(0.47, 0.87 - heelRise * depth),
                .leftFootIndex: point(0.56, 0.87),
            ]
        }
    }

    @Test func aGoodSquatHasNoErrors() {
        let result = assess(.squat, .side, squat(bottomHip: point(0.4, 0.65)))
        #expect(result.verdicts[.squatInsufficientDepth] == .absent)
        #expect(result.verdicts[.squatForwardLean] == .absent)
        #expect(result.verdicts[.squatHeelsLift] == .cantTell)
        #expect(result.cue == nil)
    }

    @Test func aShallowSquatIsFlagged() {
        let result = assess(.squat, .side, squat(bottomHip: point(0.45, 0.55)))
        #expect(result.verdicts[.squatInsufficientDepth] == .present)
        #expect(result.cue == .squatInsufficientDepth)
    }

    @Test func theHighestPriorityErrorIsTheCue() {
        let result = assess(.squat, .side, squat(bottomHip: point(0.45, 0.55), leanDegrees: 60))
        #expect(result.errorsFound == [.squatForwardLean, .squatInsufficientDepth])
        #expect(result.cue == .squatForwardLean)
    }

    @Test func heelLiftIsNotJudgedYet() {
        let result = assess(.squat, .side, squat(bottomHip: point(0.4, 0.65), heelRise: 0.04))
        #expect(result.verdicts[.squatHeelsLift] == .cantTell)
    }

    @Test func kneeValgusIsCantTellFromTheSide() {
        let result = assess(.squat, .side, squat(bottomHip: point(0.4, 0.65)))
        #expect(result.verdicts[.squatKneeValgus] == .cantTell)
    }

    @Test func poorTrackingIsCantTell() {
        let result = assess(.squat, .side, squat(bottomHip: point(0.45, 0.55), visibility: 0.2))
        #expect(result.verdicts.values.allSatisfy { $0 == .cantTell })
        #expect(result.cue == nil)
    }

    /// Front view: knees move from on the hip-to-ankle line to the given x positions at the bottom.
    private func frontSquat(bottomKneeX: (left: Double, right: Double)) -> (RepRecord, [PoseSample]) {
        makeRep { depth in
            [
                .leftShoulder: point(0.4, 0.2), .rightShoulder: point(0.6, 0.2),
                .leftHip: point(0.45, 0.45), .rightHip: point(0.55, 0.45),
                .leftKnee: lerp(point(0.44, 0.65), point(bottomKneeX.left, 0.65), depth),
                .rightKnee: lerp(point(0.56, 0.65), point(bottomKneeX.right, 0.65), depth),
                .leftAnkle: point(0.43, 0.85), .rightAnkle: point(0.57, 0.85),
            ]
        }
    }

    @Test func kneesCavingInAreFlaggedFromTheFront() {
        let result = assess(.squat, .front, frontSquat(bottomKneeX: (0.495, 0.505)))
        #expect(result.verdicts[.squatKneeValgus] == .present)
        #expect(result.cue == .squatKneeValgus)
    }

    @Test func kneesPushedOutAreFine() {
        let result = assess(.squat, .front, frontSquat(bottomKneeX: (0.42, 0.58)))
        #expect(result.verdicts[.squatKneeValgus] == .absent)
        #expect(result.verdicts[.squatForwardLean] == .cantTell)
    }

    /// Front view with 3D landmarks: the thigh swings toward the camera until the knee closes to `bottomKneeDegrees`.
    private func frontSquat3D(bottomKneeDegrees: Double) -> (RepRecord, [PoseSample]) {
        makeRep(image: { _ in [:] }, world: { depth in
            let bend = (180 - (180 - bottomKneeDegrees) * depth) * .pi / 180
            var joints: [Joint: Point3] = [:]
            for (hip, knee, ankle, x) in [(Joint.leftHip, Joint.leftKnee, Joint.leftAnkle, 0.1), (.rightHip, .rightKnee, .rightAnkle, -0.1)] {
                joints[knee] = point(x, 0, 0)
                joints[ankle] = point(x, 0.4, 0)
                joints[hip] = point(x, 0.4 * cos(bend), -0.4 * sin(bend))
            }
            return joints
        })
    }

    @Test func aDeepSquatFromTheFrontIsDeepEnough() {
        let result = assess(.squat, .front, frontSquat3D(bottomKneeDegrees: 60))
        #expect(result.verdicts[.squatInsufficientDepth] == .absent)
    }

    @Test func aShallowSquatIsFlaggedFromTheFront() {
        let result = assess(.squat, .front, frontSquat3D(bottomKneeDegrees: 110))
        #expect(result.verdicts[.squatInsufficientDepth] == .present)
    }

    @Test func frontDepthIsCantTellWithoutLegTracking() {
        let rep = makeRep(visibility: 0.2, image: { _ in [:] })
        #expect(assess(.squat, .front, rep).verdicts[.squatInsufficientDepth] == .cantTell)
    }

    @Test func olderRuleConfigsDecodeWithDefaults() throws {
        let decoded = try JSONDecoder().decode(FormRuleThresholds.self, from: Data(#"{"forwardLeanDegrees": 50}"#.utf8))
        #expect(decoded.forwardLeanDegrees == 50)
        #expect(decoded.squatDepthFrontKneeDegrees == FormRuleThresholds().squatDepthFrontKneeDegrees)
    }

    @Test func verdictsCoverExactlyTheExercisesErrors() {
        let result = assess(.squat, .front, frontSquat(bottomKneeX: (0.42, 0.58)))
        #expect(Set(result.verdicts.keys) == Set(FormError.errors(for: .squat)))
    }
}

@Suite struct PushupRuleTests {
    /// Side view, body horizontal with the feet to the right. `hipOffset` moves the hips down (positive) or up.
    private func pushup(hipOffset: Double = 0, bottomElbowX: Double = 0.45) -> (RepRecord, [PoseSample]) {
        makeRep { depth in
            [
                .leftShoulder: point(0.3, 0.5),
                .leftHip: point(0.6, 0.525 + hipOffset),
                .leftAnkle: point(0.9, 0.55),
                .leftElbow: lerp(point(0.3, 0.65), point(bottomElbowX, 0.65), depth),
                .leftWrist: point(0.3, 0.8),
            ]
        }
    }

    @Test func aStraightBodyHasNoHipErrors() {
        let result = assess(.pushup, .side, pushup())
        #expect(result.verdicts[.pushupHipsSag] == .absent)
        #expect(result.verdicts[.pushupHipsPike] == .absent)
        #expect(result.verdicts[.pushupPartialROM] == .absent)
        #expect(result.verdicts[.pushupElbowFlare] == .cantTell)
    }

    @Test func saggingHipsAreFlagged() {
        let result = assess(.pushup, .side, pushup(hipOffset: 0.08))
        #expect(result.verdicts[.pushupHipsSag] == .present)
        #expect(result.verdicts[.pushupHipsPike] == .absent)
    }

    @Test func pikedHipsAreFlagged() {
        let result = assess(.pushup, .side, pushup(hipOffset: -0.08))
        #expect(result.verdicts[.pushupHipsPike] == .present)
        #expect(result.verdicts[.pushupHipsSag] == .absent)
    }

    @Test func aShallowPushupIsFlagged() {
        // The elbow only bends to about 124 degrees.
        let result = assess(.pushup, .side, pushup(bottomElbowX: 0.38))
        #expect(result.verdicts[.pushupPartialROM] == .present)
    }

    /// Front view in metric world coordinates: y points at the floor, z runs from the shoulders to the hips.
    private func frontPushup(bottomElbowAngleFromTorso degrees: Double) -> (RepRecord, [PoseSample]) {
        let radians = degrees * .pi / 180
        return makeRep(image: { _ in [:] }) { depth in
            [
                .leftShoulder: point(-0.18, 0, 0), .rightShoulder: point(0.18, 0, 0),
                .leftHip: point(-0.12, 0, 0.5), .rightHip: point(0.12, 0, 0.5),
                .leftElbow: lerp(point(-0.18, 0.28, 0), point(-0.18 - 0.28 * sin(radians), -0.03, 0.28 * cos(radians)), depth),
                .rightElbow: lerp(point(0.18, 0.28, 0), point(0.18 + 0.28 * sin(radians), -0.03, 0.28 * cos(radians)), depth),
            ]
        }
    }

    @Test func flaredElbowsAreFlaggedFromTheFront() {
        let result = assess(.pushup, .front, frontPushup(bottomElbowAngleFromTorso: 90))
        #expect(result.verdicts[.pushupElbowFlare] == .present)
        #expect(result.verdicts[.pushupHipsSag] == .cantTell)
    }

    @Test func tuckedElbowsAreFine() {
        let result = assess(.pushup, .front, frontPushup(bottomElbowAngleFromTorso: 30))
        #expect(result.verdicts[.pushupElbowFlare] == .absent)
    }
}

@Suite struct SitupRuleTests {
    /// Side view lying with the head to the left. `extraNeckDegrees` tucks the chin as the rep goes on.
    private func situp(
        topDegrees: Double = 75,
        extraNeckDegrees: Double = 10,
        handsAtHead: Bool = true,
        feetRise: Double = 0
    ) -> (RepRecord, [PoseSample]) {
        makeRep { depth in
            let hip = point(0.5, 0.7)
            let elevation = topDegrees * depth * .pi / 180
            let torso = point(-cos(elevation), -sin(elevation))
            let face = point(sin(elevation), -cos(elevation))
            let shoulder = point(hip.x + 0.3 * torso.x, hip.y + 0.3 * torso.y)
            let neck = (26.6 + extraNeckDegrees * depth) * .pi / 180
            return [
                .leftShoulder: shoulder,
                .leftHip: hip,
                .leftKnee: point(0.65, 0.55),
                .leftAnkle: point(0.8, 0.7 - feetRise * depth),
                .nose: point(
                    shoulder.x + 0.11 * (cos(neck) * torso.x + sin(neck) * face.x),
                    shoulder.y + 0.11 * (cos(neck) * torso.y + sin(neck) * face.y)
                ),
            ]
        } world: { _ in
            let wristX = handsAtHead ? 0.08 : 0.3
            let wristY = handsAtHead ? -0.6 : 0.0
            return [
                .nose: point(0, -0.6, 0),
                .leftWrist: point(-wristX, wristY, -0.1),
                .rightWrist: point(wristX, wristY, -0.1),
            ]
        }
    }

    @Test func aGoodSitupHasNoErrors() {
        let result = assess(.situp, .side, situp())
        #expect(result.verdicts[.situpNeckPull] == .absent)
        #expect(result.verdicts[.situpFeetLift] == .absent)
        #expect(result.verdicts[.situpPartialROM] == .absent)
        #expect(result.cue == nil)
    }

    @Test func aShortSitupIsFlagged() {
        let result = assess(.situp, .side, situp(topDegrees: 45))
        #expect(result.verdicts[.situpPartialROM] == .present)
    }

    @Test func pullingOnTheNeckIsFlagged() {
        let result = assess(.situp, .side, situp(extraNeckDegrees: 50))
        #expect(result.verdicts[.situpNeckPull] == .present)
        #expect(result.cue == .situpNeckPull)
    }

    @Test func aTuckedChinWithoutHandsAtTheHeadIsNotNeckPulling() {
        let result = assess(.situp, .side, situp(extraNeckDegrees: 50, handsAtHead: false))
        #expect(result.verdicts[.situpNeckPull] == .absent)
    }

    @Test func liftingFeetAreFlagged() {
        let result = assess(.situp, .side, situp(feetRise: 0.05))
        #expect(result.verdicts[.situpFeetLift] == .present)
    }
}

@Suite struct RuleViewTests {
    @Test func viewsFollowTheTaxonomy() {
        #expect(FormRules.isMeasurable(.squatKneeValgus, from: .front))
        #expect(!FormRules.isMeasurable(.squatKneeValgus, from: .side))
        #expect(!FormRules.isMeasurable(.pushupHipsSag, from: .front))
        #expect(FormRules.isMeasurable(.situpPartialROM, from: .front))
        #expect(FormRules.isMeasurable(.situpPartialROM, from: .side))
    }

    @Test func everyErrorButHeelLiftIsMeasurableFromSomeView() {
        for error in FormError.allCases where error != .squatHeelsLift {
            #expect(CameraView.allCases.contains { FormRules.isMeasurable(error, from: $0) })
        }
    }
}

@Suite struct CueCooldownTests {
    /// Each call's answer in order; `#expect` can't call a mutating method itself.
    private func answers(_ calls: [(FormError, Double)], resetAfter: Int? = nil) -> [Bool] {
        var cooldown = CueCooldown(seconds: 8)
        return calls.enumerated().map { index, call in
            if index == resetAfter { cooldown.reset() }
            return cooldown.shouldSpeak(call.0, at: call.1)
        }
    }

    @Test func theSameCueWaitsOutTheCooldown() {
        let spoken = answers([(.squatForwardLean, 0), (.squatForwardLean, 3), (.squatForwardLean, 9)])
        #expect(spoken == [true, false, true])
    }

    @Test func aDifferentCueIsSpokenRightAway() {
        let spoken = answers([(.squatForwardLean, 0), (.squatInsufficientDepth, 1)])
        #expect(spoken == [true, true])
    }

    @Test func resetAllowsTheCueAgain() {
        let spoken = answers([(.pushupHipsSag, 0), (.pushupHipsSag, 1)], resetAfter: 1)
        #expect(spoken == [true, true])
    }
}
