#if DEBUG
import FormCoachCore
import SwiftUI

/// Screens filled with made-up data, for previews and for checking layouts on the simulator, which has no camera.
/// Launch a debug build with `-sampleScreen <name>`, for example `-sampleScreen summary`.
enum SampleScreen: String, CaseIterable, View {
    case coach
    case recording
    case framing
    case metrics
    case landscape
    case landscapeIdle = "landscape-idle"
    case summary
    case summaryEmpty = "summary-empty"
    case guide
    case guidePushup = "guide-pushup"
    case guideSitup = "guide-situp"
    case replay
    case recap

    static var fromLaunchArguments: SampleScreen? {
        UserDefaults.standard.string(forKey: "sampleScreen").flatMap(SampleScreen.init(rawValue:))
    }

    var body: some View {
        switch self {
        case .coach: SampleCoachScreen(state: .idle)
        case .recording: SampleCoachScreen(state: .recording, feedback: RepFeedback(cue: .squatKneeValgus, source: .rules))
        case .framing: SampleCoachScreen(state: .recording, framingHint: .partlyOutOfFrame)
        case .metrics: SampleCoachScreen(state: .recording, feedback: RepFeedback(cue: nil, source: .model), showsMetrics: true)
        case .landscape:
            // The simulator can't be turned from the command line, so the landscape layout is drawn sideways.
            SidewaysScreen {
                SampleCoachScreen(state: .recording, exercise: .pushup, view: .side, feedback: RepFeedback(cue: .pushupHipsSag, source: .model))
            }
        case .landscapeIdle:
            SidewaysScreen {
                SampleCoachScreen(state: .idle, exercise: .situp, view: .front)
            }
        case .summary: SetSummaryView(recap: .sample)
        case .summaryEmpty: SetSummaryView(recap: .sampleEmpty)
        case .guide: SetupGuideView(placement: .recommended(for: .squat, view: .front))
        case .guidePushup: SetupGuideView(placement: .recommended(for: .pushup, view: .side))
        case .guideSitup: SetupGuideView(placement: .recommended(for: .situp, view: .front))
        case .replay:
            if let replay = Replay.fromLaunchArguments { ReplayScreen(replay: replay) } else { Text("No -replaySet") }
        case .recap:
            if let replay = Replay.fromLaunchArguments { ReplayRecapScreen(replay: replay) } else { Text("No -replaySet") }
        }
    }
}

/// The coach view over a stand-in for the camera: a dark backdrop and a skeleton.
struct SampleCoachScreen: View {
    var state: RecordingState
    var exercise = Exercise.squat
    var view = CameraView.front
    var feedback: RepFeedback?
    var framingHint: FramingMonitor.Problem?
    var showsMetrics = false

    @State private var model = LiveViewModel()
    @State private var metrics = false
    @State private var research = false

    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.navy, .black], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            SampleSkeleton(pose: exercise == .squat ? .sampleStanding : .samplePlank, color: feedback?.cue == nil ? Theme.teal : Theme.coral)
                .ignoresSafeArea()
            CoachOverlay(model: model, showsMetrics: $metrics, isResearchMode: $research) {}
        }
        .onAppear {
            metrics = showsMetrics
            model.exercise = exercise
            model.view = view
            var snapshot = LiveSnapshot()
            snapshot.repCount = state == .idle ? 0 : 7
            snapshot.rotationAngle = exercise == .squat ? 90 : 0
            snapshot.pose = exercise == .squat ? .sampleStanding : .samplePlank
            snapshot.fps = 29.8
            snapshot.inferenceMs = 31.2
            snapshot.confidence = 0.93
            snapshot.feedbackLatencyMs = 68
            snapshot.modelLatencyMs = 0.4
            model.showSample(
                state: state,
                snapshot: snapshot,
                feedback: feedback,
                framingHint: framingHint,
                elapsedSeconds: state == .recording ? 42 : nil
            )
        }
    }
}

/// Lays out its content at the screen's size turned sideways, then rotates it back to fit.
struct SidewaysScreen<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { proxy in
            content
                .frame(width: proxy.size.height, height: proxy.size.width)
                .rotationEffect(.degrees(90))
                .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
        .ignoresSafeArea()
    }
}

/// Draws a pose aspect-fit into the view, without the preview layer the live skeleton converts through.
private struct SampleSkeleton: View {
    let pose: PoseFrame
    let color: Color

    var body: some View {
        Canvas { context, size in
            let isLandscape = pose == .samplePlank
            let image = isLandscape ? CGSize(width: 16, height: 9) : CGSize(width: 9, height: 16)
            let scale = min(size.width / image.width, size.height / image.height)
            let origin = CGPoint(x: (size.width - image.width * scale) / 2, y: (size.height - image.height * scale) / 2)
            func point(_ joint: Joint) -> CGPoint {
                let landmark = pose.landmarks[joint.rawValue]
                return CGPoint(x: origin.x + CGFloat(landmark.x) * image.width * scale, y: origin.y + CGFloat(landmark.y) * image.height * scale)
            }
            for (start, end) in Skeleton.bones {
                var path = Path()
                path.move(to: point(start))
                path.addLine(to: point(end))
                context.stroke(path, with: .color(color), lineWidth: 3)
            }
            for joint in Joint.allCases where joint != .nose {
                let center = point(joint)
                context.fill(Path(ellipseIn: CGRect(x: center.x - 4, y: center.y - 4, width: 8, height: 8)), with: .color(.white))
            }
        }
    }
}

extension PoseFrame {
    private static func sample(_ points: [Joint: (Float, Float)]) -> PoseFrame {
        var landmarks = Array(repeating: PoseLandmark(x: 0.5, y: 0.2, z: 0, visibility: 0.95), count: PoseFrame.landmarkCount)
        for (joint, point) in points {
            landmarks[joint.rawValue].x = point.0
            landmarks[joint.rawValue].y = point.1
        }
        return PoseFrame(landmarks: landmarks, world: landmarks)
    }

    /// Standing, facing the camera, in a portrait picture.
    static let sampleStanding = sample([
        .nose: (0.5, 0.24),
        .leftShoulder: (0.41, 0.31), .rightShoulder: (0.59, 0.31),
        .leftElbow: (0.38, 0.42), .rightElbow: (0.62, 0.42),
        .leftWrist: (0.4, 0.52), .rightWrist: (0.6, 0.52),
        .leftHip: (0.45, 0.54), .rightHip: (0.55, 0.54),
        .leftKnee: (0.44, 0.69), .rightKnee: (0.56, 0.69),
        .leftAnkle: (0.44, 0.84), .rightAnkle: (0.56, 0.84),
        .leftHeel: (0.45, 0.86), .rightHeel: (0.55, 0.86),
        .leftFootIndex: (0.42, 0.87), .rightFootIndex: (0.58, 0.87),
    ])

    /// A push-up plank from the side, in a landscape picture.
    static let samplePlank = sample([
        .nose: (0.2, 0.52),
        .leftShoulder: (0.27, 0.56), .rightShoulder: (0.28, 0.57),
        .leftElbow: (0.27, 0.68), .rightElbow: (0.28, 0.69),
        .leftWrist: (0.27, 0.8), .rightWrist: (0.28, 0.81),
        .leftHip: (0.5, 0.62), .rightHip: (0.51, 0.63),
        .leftKnee: (0.65, 0.68), .rightKnee: (0.66, 0.69),
        .leftAnkle: (0.79, 0.74), .rightAnkle: (0.8, 0.75),
        .leftHeel: (0.81, 0.72), .rightHeel: (0.82, 0.73),
        .leftFootIndex: (0.8, 0.8), .rightFootIndex: (0.81, 0.81),
    ])
}

extension SetRecap {
    /// Seven squats: mostly knees caving in, one rep the rules couldn't judge, and the model disagreeing on a few.
    static let sample = SetRecap(id: "sample", exercise: .squat, view: .front, source: .rules, seconds: 48, reps: [
        Rep(index: 0, seconds: 2.4, rules: [], model: [], source: .rules),
        Rep(index: 1, seconds: 2.2, rules: [.squatKneeValgus], model: [.squatKneeValgus], source: .rules),
        Rep(index: 2, seconds: 2.1, rules: [.squatKneeValgus, .squatInsufficientDepth], model: [.squatKneeValgus], source: .rules),
        Rep(index: 3, seconds: 2.5, rules: [], model: [], source: .rules),
        Rep(index: 4, seconds: 2.0, rules: [.squatKneeValgus], model: [], source: .rules),
        Rep(index: 5, seconds: 2.3, rules: nil, model: [], source: .rules),
        Rep(index: 6, seconds: 2.2, rules: [], model: [.squatInsufficientDepth], source: .rules),
    ])

    /// A set stopped before any rep was counted.
    static let sampleEmpty = SetRecap(id: "empty", exercise: .pushup, view: .side, source: .rules, seconds: 21, reps: [])
}

#Preview("Coach, idle") { SampleScreen.coach.preferredColorScheme(.dark) }
#Preview("Coach, recording") { SampleScreen.recording.preferredColorScheme(.dark) }
#Preview("Coach, step back") { SampleScreen.framing.preferredColorScheme(.dark) }
#Preview("Coach, metrics") { SampleScreen.metrics.preferredColorScheme(.dark) }
#Preview("Coach, landscape", traits: .landscapeLeft) {
    SampleCoachScreen(state: .recording, exercise: .pushup, view: .side, feedback: RepFeedback(cue: .pushupHipsSag, source: .model))
        .preferredColorScheme(.dark)
}
#Preview("Summary") { SampleScreen.summary.preferredColorScheme(.dark) }
#Preview("Summary, no reps") { SampleScreen.summaryEmpty.preferredColorScheme(.dark) }
#endif
