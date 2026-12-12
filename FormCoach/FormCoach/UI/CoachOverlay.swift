import FormCoachCore
import SwiftUI

/// The default live screen: a big rep count, the exercise, the latest cue, and one button to start and stop a set.
/// Research mode replaces it with the recording controls from before.
struct CoachOverlay: View {
    @Bindable var model: LiveViewModel
    @Binding var showsMetrics: Bool
    @Binding var isResearchMode: Bool
    let onShowGuide: () -> Void

    private var placement: PhonePlacement { .recommended(for: model.exercise, view: model.view) }

    var body: some View {
        GeometryReader { proxy in
            // Push-ups and sit-ups are filmed in landscape, where a single column would leave no room for the person.
            if proxy.size.width > proxy.size.height {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 10) {
                        status
                        framingHint
                        Spacer(minLength: 0)
                        cue
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    VStack(alignment: .trailing, spacing: 10) {
                        CoachRepCount(model: model, isCompact: true)
                        Spacer(minLength: 0)
                        controls
                    }
                    .frame(width: 340)
                }
            } else {
                VStack(spacing: 10) {
                    HStack(alignment: .top, spacing: 10) {
                        status
                        CoachRepCount(model: model, isCompact: false)
                    }
                    framingHint
                    Spacer(minLength: 0)
                    cue
                    controls
                }
            }
        }
        .padding(12)
        .fontDesign(.rounded)
        .animation(.easeOut(duration: 0.2), value: model.repFeedback)
        .animation(.easeOut(duration: 0.25), value: model.framingHint)
        .animation(.easeOut(duration: 0.25), value: model.recordingState)
    }

    /// The exercise, the metrics when they're on, and any error.
    private var status: some View {
        VStack(alignment: .leading, spacing: 8) {
            ExerciseBadge(exercise: model.exercise, view: model.view, startedAt: model.recordingStartedAt)
            if showsMetrics {
                CoachMetrics(model: model)
            }
            if let error = model.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.white)
                    .padding(10)
                    .background(Theme.coral.opacity(0.9), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var framingHint: some View {
        if let problem = model.framingHint, model.recordingState != .saving {
            FramingHintView(problem: problem)
                .frame(maxWidth: .infinity)
                .transition(.opacity)
        }
    }

    @ViewBuilder
    private var cue: some View {
        if let feedback = model.repFeedback {
            CueBubble(feedback: feedback)
                .frame(maxWidth: .infinity)
                .transition(.scale(scale: 0.9).combined(with: .opacity))
        }
    }

    private var controls: some View {
        VStack(spacing: 12) {
            if model.recordingState == .idle {
                Picker("Exercise", selection: $model.exercise) {
                    ForEach(Exercise.allCases) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.segmented)

                Picker("Phone position", selection: $model.view) {
                    ForEach(CameraView.allCases) { Text("\($0.displayName) view").tag($0) }
                }
                .pickerStyle(.segmented)

                PlacementStrip(model: model, placement: placement, action: onShowGuide)
            }
            HStack {
                settingsMenu
                Spacer()
                StartStopButton(model: model)
                Spacer()
                Button("Phone setup", systemImage: "questionmark.circle", action: onShowGuide)
                    .labelStyle(.iconOnly)
                    .font(.title2)
                    .disabled(model.isBusy)
                    .accessibilityHint("Shows where to put the phone.")
            }
            .tint(.white)
        }
        .padding(12)
        .overlayCard()
        .disabled(model.recordingState == .saving)
    }

    private var settingsMenu: some View {
        Menu {
            Picker("Feedback from", selection: $model.feedbackSource) {
                ForEach(FeedbackSource.allCases) { Text($0.displayName).tag($0) }
            }
            .pickerStyle(.menu)
            if let note = model.feedbackSourceNote {
                Text(note)
            }
            Picker("Camera", selection: $model.cameraPosition) {
                ForEach(CameraPosition.allCases) { Text($0.displayName).tag($0) }
            }
            .pickerStyle(.menu)
            Toggle("Cues between sets", isOn: $model.feedbackEnabled)
            Button("Reset Count", systemImage: "arrow.counterclockwise") {
                model.resetCount()
            }
            Section {
                Toggle("Show metrics", isOn: $showsMetrics)
                Toggle("Research mode", isOn: $isResearchMode)
                Text("Sets started here aren't saved. Research mode records them for the study.")
            }
        } label: {
            Label("Settings", systemImage: "slider.horizontal.3")
                .labelStyle(.iconOnly)
                .font(.title2)
        }
        .disabled(model.isBusy)
    }
}

/// The exercise and view, and the time since the set started while one is recording.
struct ExerciseBadge: View {
    let exercise: Exercise
    let view: CameraView
    let startedAt: Date?

    var body: some View {
        HStack(spacing: 8) {
            if let startedAt {
                Circle()
                    .fill(Theme.coral)
                    .frame(width: 9, height: 9)
                TimelineView(.periodic(from: startedAt, by: 1)) { context in
                    Text(context.date.timeIntervalSince(startedAt).clockText)
                        .monospacedDigit()
                }
                .accessibilityLabel("Recording")
            }
            Text("\(exercise.displayName) · \(view.displayName) view")
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Theme.overlay, in: Capsule())
    }
}

/// Reads `snapshot`, which changes on every pose result, so only this view rebuilds that often.
private struct CoachRepCount: View {
    let model: LiveViewModel
    /// Smaller in landscape, where the count shares a column with the controls.
    let isCompact: Bool

    var body: some View {
        let count = model.snapshot.repCount
        VStack(spacing: -6) {
            Text("\(count)")
                .font(.system(size: isCompact ? 60 : 80, weight: .bold, design: .rounded).monospacedDigit())
                .contentTransition(.numericText(value: Double(count)))
                .minimumScaleFactor(0.5)
                .lineLimit(1)
            Text("REPS")
                .font(.caption.weight(.bold))
                .tracking(2)
                .foregroundStyle(Theme.teal)
        }
        .foregroundStyle(.white)
        .frame(minWidth: 112)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .overlayCard()
        .animation(.snappy, value: count)
        // A tap for each counted rep, only when cues are on, so an uncoached participant's phone stays quiet.
        .sensoryFeedback(trigger: count) { old, new in
            model.isCoaching && new > old ? .increase : nil
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(count == 1 ? "1 rep" : "\(count) reps")
        .accessibilityAddTraits(.updatesFrequently)
    }
}

/// The research metrics over the coach view, for showing speed in a demo.
private struct CoachMetrics: View {
    let model: LiveViewModel

    var body: some View {
        MetricsHUD(snapshot: model.snapshot)
    }
}

/// What the last rep got: a cue to fix, or a good rep. The source is kept small, since the person only needs the cue.
struct CueBubble: View {
    let feedback: RepFeedback

    var body: some View {
        VStack(spacing: 3) {
            Text(feedback.coachText)
                .font(.title2.bold())
                .multilineTextAlignment(.center)
            Label(feedback.source.displayName, systemImage: feedback.source.symbolName)
                .font(.caption2.weight(.semibold))
                .opacity(0.85)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .background((feedback.cue == nil ? Theme.teal : Theme.coral).opacity(0.94), in: Capsule())
        .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(feedback.coachText), from the \(feedback.source.displayName.lowercased())")
    }
}

struct FramingHintView: View {
    let problem: FramingMonitor.Problem

    private var text: String {
        switch problem {
        case .noPerson: "Step into view"
        case .partlyOutOfFrame: "Step back so your whole body is in frame"
        }
    }

    var body: some View {
        Label(text, systemImage: "person.fill.viewfinder")
            .font(.headline)
            .multilineTextAlignment(.center)
            .foregroundStyle(Theme.navy)
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .background(Theme.amber, in: Capsule())
            .accessibilityAddTraits(.isStaticText)
    }
}

/// The phone placement in one line, with a warning when the phone is turned the wrong way. Tapping it opens the guide.
private struct PlacementStrip: View {
    let model: LiveViewModel
    let placement: PhonePlacement
    let action: () -> Void

    /// From the capture, not the screen, so it's right even with the screen's rotation lock on. Reads `snapshot`.
    private var isTurnedWrong: Bool {
        let isPortrait = Int(model.snapshot.rotationAngle.rounded()) % 180 == 90
        return isPortrait != (placement.orientation == .portrait)
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                if isTurnedWrong {
                    Label("Turn the phone to \(placement.orientation.rawValue)", systemImage: "rotate.right.fill")
                        .foregroundStyle(Theme.amber)
                        .font(.footnote.weight(.semibold))
                }
                HStack(spacing: 8) {
                    Image(systemName: placement.orientation == .portrait ? "iphone" : "iphone.landscape")
                    Text("\(placement.orientation.displayName) · \(placement.distanceLabel) · \(placement.heightLabel)")
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .opacity(0.6)
                }
                .font(.footnote.weight(.medium))
                .foregroundStyle(.white.opacity(0.9))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "Phone setup: \(placement.orientation.rawValue), \(placement.distanceLabel) away, \(placement.heightLabel.lowercased())"
                + (isTurnedWrong ? ". Turn the phone to \(placement.orientation.rawValue)." : "")
        )
        .accessibilityHint("Shows where to put the phone.")
        .accessibilityAddTraits(.isButton)
    }
}

private struct StartStopButton: View {
    let model: LiveViewModel

    var body: some View {
        switch model.recordingState {
        case .idle:
            Button {
                model.beginCoachSet()
            } label: {
                Label("Start", systemImage: "play.fill")
                    .font(.title3.bold())
                    .frame(minWidth: 130, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .tint(Theme.teal)
            .accessibilityLabel("Start set")
            .accessibilityHint("Counts down from 5, then counts your reps.")
        case .countdown:
            Button {
                model.cancelCountdown()
            } label: {
                Text("Cancel")
                    .font(.title3.bold())
                    .frame(minWidth: 130, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .tint(.white)
            .accessibilityLabel("Cancel countdown")
        case .recording:
            Button {
                model.stopSet()
            } label: {
                Label("Stop", systemImage: "stop.fill")
                    .font(.title3.bold())
                    .frame(minWidth: 130, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .tint(Theme.coral)
            .accessibilityLabel("Stop set")
            .accessibilityHint("Ends the set and shows a summary.")
        case .saving:
            ProgressView()
                .tint(.white)
                .frame(minWidth: 130, minHeight: 44)
                .accessibilityLabel("Finishing the set")
        }
    }
}
