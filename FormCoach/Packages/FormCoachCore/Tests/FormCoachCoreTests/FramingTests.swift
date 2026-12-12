import Foundation
import Testing
@testable import FormCoachCore

/// A pose with every landmark in the middle of the picture and fully visible.
private func visiblePose() -> PoseFrame {
    let landmarks = Array(repeating: PoseLandmark(x: 0.5, y: 0.5, z: 0, visibility: 0.9), count: PoseFrame.landmarkCount)
    return PoseFrame(landmarks: landmarks, world: landmarks)
}

private func hiding(_ joints: [Joint], in pose: PoseFrame) -> PoseFrame {
    var pose = pose
    for joint in joints {
        pose.landmarks[joint.rawValue].visibility = 0.1
    }
    return pose
}

@Suite struct FramingMonitorTests {
    @Test func aFullyVisiblePoseIsFramed() {
        for exercise in Exercise.allCases {
            for view in CameraView.allCases {
                #expect(FramingMonitor.problem(with: visiblePose(), exercise: exercise, view: view) == nil)
            }
        }
    }

    @Test func noPoseMeansNoPerson() {
        #expect(FramingMonitor.problem(with: nil, exercise: .squat, view: .front) == .noPerson)
    }

    @Test func hiddenAnklesAreOutOfFrameForASquat() {
        let pose = hiding([.leftAnkle], in: visiblePose())
        #expect(FramingMonitor.problem(with: pose, exercise: .squat, view: .front) == .partlyOutOfFrame)
    }

    @Test func aJointOutsideThePictureIsOutOfFrameEvenIfVisible() {
        var pose = visiblePose()
        pose.landmarks[Joint.rightAnkle.rawValue].y = 1.08
        #expect(FramingMonitor.problem(with: pose, exercise: .squat, view: .front) == .partlyOutOfFrame)
    }

    @Test func aSideViewNeedsOnlyTheNearSide() {
        let farSideHidden = hiding([.rightShoulder, .rightHip, .rightKnee, .rightAnkle], in: visiblePose())
        #expect(FramingMonitor.problem(with: farSideHidden, exercise: .squat, view: .side) == nil)
        #expect(FramingMonitor.problem(with: farSideHidden, exercise: .squat, view: .front) == .partlyOutOfFrame)
        // Half of each side isn't enough.
        let mixed = hiding([.rightShoulder, .leftAnkle], in: visiblePose())
        #expect(FramingMonitor.problem(with: mixed, exercise: .squat, view: .side) == .partlyOutOfFrame)
    }

    @Test func aFrontPushupDoesNotNeedTheLegs() {
        let legsHidden = hiding([.leftHip, .rightHip, .leftKnee, .rightKnee, .leftAnkle, .rightAnkle], in: visiblePose())
        #expect(FramingMonitor.problem(with: legsHidden, exercise: .pushup, view: .front) == nil)
        #expect(FramingMonitor.problem(with: legsHidden, exercise: .pushup, view: .side) == .partlyOutOfFrame)
    }

    @Test func theHintWaitsAboutASecond() {
        var monitor = FramingMonitor()
        #expect(monitor.update(nil, exercise: .squat, view: .front, at: 10.0) == nil)
        #expect(monitor.update(nil, exercise: .squat, view: .front, at: 10.9) == nil)
        #expect(monitor.update(nil, exercise: .squat, view: .front, at: 11.0) == .noPerson)
    }

    @Test func aBriefDropoutShowsNoHint() {
        var monitor = FramingMonitor()
        let pose = visiblePose()
        _ = monitor.update(nil, exercise: .squat, view: .front, at: 0)
        _ = monitor.update(nil, exercise: .squat, view: .front, at: 0.8)
        #expect(monitor.update(pose, exercise: .squat, view: .front, at: 0.85) == nil)
        // The wait starts over after the person is back in view.
        #expect(monitor.update(nil, exercise: .squat, view: .front, at: 1.2) == nil)
        #expect(monitor.update(nil, exercise: .squat, view: .front, at: 2.1) == nil)
        #expect(monitor.update(nil, exercise: .squat, view: .front, at: 2.2) == .noPerson)
    }

    @Test func theHintClearsShortlyAfterThePersonIsBack() {
        var monitor = FramingMonitor()
        let pose = visiblePose()
        _ = monitor.update(nil, exercise: .squat, view: .front, at: 0)
        #expect(monitor.update(nil, exercise: .squat, view: .front, at: 1) == .noPerson)
        #expect(monitor.update(pose, exercise: .squat, view: .front, at: 1.1) == .noPerson)
        #expect(monitor.update(pose, exercise: .squat, view: .front, at: 1.3) == .noPerson)
        #expect(monitor.update(pose, exercise: .squat, view: .front, at: 1.45) == nil)
    }

    @Test func theHintFollowsWhatIsWrongNow() {
        var monitor = FramingMonitor()
        let partial = hiding([.leftKnee], in: visiblePose())
        _ = monitor.update(nil, exercise: .squat, view: .front, at: 0)
        #expect(monitor.update(partial, exercise: .squat, view: .front, at: 1) == .partlyOutOfFrame)
    }

    @Test func resetClearsTheHint() {
        var monitor = FramingMonitor()
        _ = monitor.update(nil, exercise: .squat, view: .front, at: 0)
        _ = monitor.update(nil, exercise: .squat, view: .front, at: 1)
        monitor.reset()
        #expect(monitor.hint == nil)
        #expect(monitor.update(nil, exercise: .squat, view: .front, at: 1.5) == nil)
    }
}

@Suite struct PhonePlacementTests {
    @Test func squatsArePortraitAndTheRestLandscape() {
        for view in CameraView.allCases {
            #expect(PhonePlacement.recommended(for: .squat, view: view).orientation == .portrait)
            #expect(PhonePlacement.recommended(for: .pushup, view: view).orientation == .landscape)
            #expect(PhonePlacement.recommended(for: .situp, view: view).orientation == .landscape)
        }
    }

    @Test func distancesMatchRecordingDay() {
        #expect(PhonePlacement.recommended(for: .squat, view: .front).distanceLabel == "2.5–3 m")
        #expect(PhonePlacement.recommended(for: .pushup, view: .front).distanceLabel == "1.5–2 m")
        #expect(PhonePlacement.recommended(for: .situp, view: .side).distanceLabel == "2–3 m")
    }

    @Test func everyPlacementSaysWhichWayToTurnThePhoneAndWhereToPutIt() {
        for exercise in Exercise.allCases {
            for view in CameraView.allCases {
                let placement = PhonePlacement.recommended(for: exercise, view: view)
                #expect(placement.steps.count >= 3)
                #expect(placement.steps[0].contains(placement.orientation.rawValue))
                if view == .side {
                    #expect(placement.steps[1].contains("to your side"))
                }
                #expect(placement.distanceMeters.lowerBound >= 1)
                #expect(placement.heightMeters.upperBound <= 1.2)
            }
        }
    }
}
