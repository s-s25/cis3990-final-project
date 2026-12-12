#if DEBUG
import AVFoundation
import Combine
import FormCoachCore
import SwiftUI

/// Plays a recorded set back through the coach screen, for the demo video: the set's own video and skeleton, with
/// the rep count and cues the app produced live, at the moments it produced them. Nothing is recomputed.
///
/// Launch a debug build on the simulator with
/// `-sampleScreen replay -replaySet /path/to/<setId>.json [-replayFrom 3] [-replayTo 12] [-replaySource model]`.
/// The video is the `.mp4` next to the set file. `-sampleScreen recap` with the same `-replaySet` shows the set's
/// end-of-set summary.
struct ReplayScreen: View {
    let replay: Replay

    @State private var player: AVPlayer
    @State private var model = LiveViewModel()
    @State private var metrics = false
    @State private var research = false
    private let tick = Timer.publish(every: 1.0 / 30, on: .main, in: .common).autoconnect()

    init(replay: Replay) {
        self.replay = replay
        _player = State(initialValue: AVPlayer(url: replay.videoURL))
    }

    var body: some View {
        let content = ZStack {
            Color.black.ignoresSafeArea()
            PlayerLayerView(player: player).ignoresSafeArea()
            ReplaySkeleton(
                pose: model.snapshot.pose,
                imageSize: replay.imageSize,
                highlight: model.repFeedback?.cue == nil ? nil : Theme.coral
            )
            .ignoresSafeArea()
            CoachOverlay(model: model, showsMetrics: $metrics, isResearchMode: $research) {}
        }
        Group {
            if replay.isLandscape {
                SidewaysScreen { content }
            } else {
                content
            }
        }
        .statusBarHidden(replay.isLandscape)
        .onAppear {
            model.exercise = replay.record.exercise
            model.view = replay.record.view
            player.isMuted = true
            player.seek(to: CMTime(seconds: replay.from, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { _ in
                Task { @MainActor in player.play() }
            }
        }
        .onReceive(tick) { _ in update() }
    }

    private func update() {
        let seconds = player.currentTime().seconds
        guard seconds.isFinite else { return }
        if let to = replay.to, seconds >= to {
            player.pause()
        }
        let state = replay.state(atMs: Int64(seconds * 1000))
        var snapshot = LiveSnapshot()
        snapshot.pose = state.pose
        snapshot.rotationAngle = replay.record.capture.rotationAngle
        snapshot.repCount = state.repCount
        model.showSample(
            state: .recording,
            snapshot: snapshot,
            feedback: state.feedback,
            elapsedSeconds: seconds
        )
    }
}

/// A recorded set and what the coach screen showed at each moment of it.
struct Replay {
    let record: SetRecord
    let videoURL: URL
    let from: Double
    let to: Double?
    let source: FeedbackSource
    /// How long a cue stays on screen, as in `LiveViewModel`.
    private static let feedbackSeconds: Int64 = 2000
    /// When the app reached its verdict after a rep ended, if the set didn't record it.
    private static let defaultLatencyMs = 72.0

    struct State {
        var pose: PoseFrame?
        var repCount: Int
        var feedback: RepFeedback?
    }

    static var fromLaunchArguments: Replay? {
        let defaults = UserDefaults.standard
        guard let path = defaults.string(forKey: "replaySet"),
              let data = FileManager.default.contents(atPath: path),
              let record = try? SetRecord.decode(from: data)
        else { return nil }
        let url = URL(fileURLWithPath: path).deletingPathExtension().appendingPathExtension("mp4")
        let to = defaults.object(forKey: "replayTo") == nil ? nil : defaults.double(forKey: "replayTo")
        let source: FeedbackSource = defaults.string(forKey: "replaySource") == "model" ? .model : .rules
        return Replay(record: record, videoURL: url, from: defaults.double(forKey: "replayFrom"), to: to, source: source)
    }

    var isLandscape: Bool { record.capture.width > record.capture.height }
    var imageSize: CGSize { CGSize(width: record.capture.width, height: record.capture.height) }

    func state(atMs ms: Int64) -> State {
        let pose = record.frames.last(where: { $0.ptsMs <= ms && $0.landmarks != nil }).flatMap { frame -> PoseFrame? in
            guard let landmarks = frame.landmarks else { return nil }
            return PoseFrame(landmarks: landmarks, world: frame.world ?? landmarks)
        }
        var count = 0
        var feedback: RepFeedback?
        for rep in record.reps {
            let assessment = record.assessments.first { $0.repIndex == rep.index }
            let decided = rep.endPtsMs + Int64(assessment?.decisionLatencyMs ?? Self.defaultLatencyMs)
            guard decided <= ms else { break }
            count += 1
            feedback = nil
            guard ms - decided < Self.feedbackSeconds else { continue }
            if source == .model, let modelResult = record.modelAssessments?.first(where: { $0.repIndex == rep.index }) {
                feedback = RepFeedback(cue: modelResult.cue, source: .model)
            } else if let assessment, assessment.verdicts.values.contains(where: { $0 != .cantTell }) {
                feedback = RepFeedback(cue: assessment.cue, source: .rules)
            }
        }
        return State(pose: pose, repCount: count, feedback: feedback)
    }
}

/// The video under the coach screen, fitted like the camera preview.
private struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> HostView {
        let view = HostView()
        view.backgroundColor = .black
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ uiView: HostView, context: Context) {}

    final class HostView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}

/// The live skeleton's look, drawn aspect-fit over the video instead of through a capture preview layer.
private struct ReplaySkeleton: View {
    let pose: PoseFrame?
    let imageSize: CGSize
    let highlight: Color?
    private static let minVisibility: Float = 0.5

    var body: some View {
        Canvas { context, size in
            guard let pose else { return }
            let scale = min(size.width / imageSize.width, size.height / imageSize.height)
            let origin = CGPoint(x: (size.width - imageSize.width * scale) / 2, y: (size.height - imageSize.height * scale) / 2)
            func point(_ joint: Joint) -> CGPoint {
                let landmark = pose.landmarks[joint.rawValue]
                return CGPoint(
                    x: origin.x + CGFloat(landmark.x) * imageSize.width * scale,
                    y: origin.y + CGFloat(landmark.y) * imageSize.height * scale
                )
            }
            func visible(_ joint: Joint) -> Bool { pose.landmarks[joint.rawValue].visibility >= Self.minVisibility }
            for (start, end) in Skeleton.bones {
                var path = Path()
                path.move(to: point(start))
                path.addLine(to: point(end))
                let reliable = visible(start) && visible(end)
                context.stroke(path, with: .color(reliable ? highlight ?? Theme.teal : .yellow.opacity(0.4)), lineWidth: 4)
            }
            for joint in Joint.allCases where joint != .nose {
                let center = point(joint)
                let dot = CGRect(x: center.x - 4, y: center.y - 4, width: 8, height: 8)
                context.fill(Path(ellipseIn: dot), with: .color(visible(joint) ? .white : .yellow.opacity(0.4)))
            }
        }
    }
}

/// A recorded set's end-of-set summary.
struct ReplayRecapScreen: View {
    let replay: Replay

    var body: some View {
        SetSummaryView(recap: SetRecap(record: replay.record))
    }
}
#endif
