import FormCoachCore
import SwiftUI

struct LiveView: View {
    @State private var model = LiveViewModel()
    @State private var isShowingSetup = false
    @State private var isShowingRecordings = false
    @State private var isShowingGuide = false
    /// Off by default, so the app opens as a coach. On, the screen is the recording setup from before: the metrics,
    /// the participant sheet, saved sets, and every pose and feedback setting.
    @AppStorage("researchMode") private var isResearchMode = false
    /// The metrics over the coach view. Research mode always shows them.
    @AppStorage("showMetrics") private var showsMetrics = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CameraPreview(layer: model.previewLayer)
                .ignoresSafeArea()
            LiveSkeleton(model: model, isResearchMode: isResearchMode)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            if isResearchMode {
                VStack(spacing: 8) {
                    LiveTopBar(model: model)
                    messages
                    Spacer()
                    feedback
                    controls
                }
                .padding(12)
                .animation(.easeOut(duration: 0.2), value: model.repFeedback)
            } else {
                CoachOverlay(model: model, showsMetrics: $showsMetrics, isResearchMode: $isResearchMode) {
                    isShowingGuide = true
                }
            }

            if case .countdown(let seconds) = model.recordingState {
                countdown(seconds)
            }
        }
        .onAppear { model.onAppear() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                model.handleBackgrounded()
            }
        }
        .sheet(isPresented: $isShowingSetup) {
            SetSetupSheet(model: model) { model.beginSet() }
        }
        .sheet(isPresented: $isShowingRecordings) {
            RecordingsView()
        }
        .sheet(item: $model.recap) { recap in
            SetSummaryView(recap: recap)
        }
        .sheet(isPresented: $isShowingGuide) {
            SetupGuideView(placement: .recommended(for: model.exercise, view: model.view))
        }
    }

    @ViewBuilder
    private var messages: some View {
        if let error = model.errorMessage {
            banner(error, color: .red)
        }
        // Shown as well as an error, which stays up and would otherwise hide every later set's result.
        if let status = model.statusMessage {
            banner(status, color: .blue)
        }
    }

    @ViewBuilder
    private var feedback: some View {
        if let feedback = model.repFeedback {
            VStack(spacing: 0) {
                Text(feedback.text)
                    .font(.title2.bold())
                Text(feedback.source.displayName)
                    .font(.caption2.weight(.semibold))
                    .opacity(0.8)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background((feedback.cue == nil ? Color.green : .red).opacity(0.85), in: Capsule())
            .transition(.opacity)
        }
    }

    private func banner(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.white)
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(color.opacity(0.8), in: RoundedRectangle(cornerRadius: 8))
    }

    private var controls: some View {
        VStack(spacing: 8) {
            Picker("Exercise", selection: $model.exercise) {
                ForEach(Exercise.allCases) { Text($0.displayName).tag($0) }
            }
            .pickerStyle(.segmented)
            .disabled(model.isBusy)

            Picker("View", selection: $model.view) {
                ForEach(CameraView.allCases) { Text($0.displayName).tag($0) }
            }
            .pickerStyle(.segmented)
            .disabled(model.isBusy)

            HStack {
                settingsMenu
                Spacer()
                recordButton
                Spacer()
                Button("Recordings", systemImage: "list.bullet") {
                    isShowingRecordings = true
                }
                .labelStyle(.iconOnly)
                .font(.title2)
                .disabled(model.isBusy)
            }
            .tint(.white)
        }
        .padding(10)
        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 12))
        .disabled(model.recordingState == .saving)
    }

    private var settingsMenu: some View {
        Menu {
            // Inline, so switching models for a speed comparison takes one tap once the menu is open.
            Section("Pose model") {
                Picker("Pose model", selection: $model.model) {
                    ForEach(PoseModel.allCases) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.inline)
            }
            Picker("Camera", selection: $model.cameraPosition) {
                ForEach(CameraPosition.allCases) { Text($0.displayName).tag($0) }
            }
            .pickerStyle(.menu)
            Picker("Processor", selection: $model.accelerator) {
                ForEach(PoseAccelerator.allCases) { Text($0.displayName).tag($0) }
            }
            .pickerStyle(.menu)
            Toggle("Live feedback", isOn: $model.feedbackEnabled)
            Picker("Feedback from", selection: $model.feedbackSource) {
                ForEach(FeedbackSource.allCases) { Text($0.displayName).tag($0) }
            }
            .pickerStyle(.menu)
            if let note = model.feedbackSourceNote {
                Text(note)
            }
            if model.view == .front {
                Picker("Front signal", selection: $model.frontVariant) {
                    ForEach(FrontSignalVariant.allCases) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.menu)
            }
            Button("Reset Count", systemImage: "arrow.counterclockwise") {
                model.resetCount()
            }
            Section {
                Toggle("Research mode", isOn: $isResearchMode)
            }
        } label: {
            Label("Settings", systemImage: "slider.horizontal.3")
                .labelStyle(.iconOnly)
                .font(.title2)
        }
        .disabled(model.isBusy)
    }

    @ViewBuilder
    private var recordButton: some View {
        switch model.recordingState {
        case .idle:
            Button {
                isShowingSetup = true
            } label: {
                Label("Record Set", systemImage: "record.circle")
                    .font(.headline)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
        case .countdown:
            Button("Cancel") {
                model.cancelCountdown()
            }
            .buttonStyle(.bordered)
            .tint(.white)
        case .recording:
            Button {
                model.stopSet()
            } label: {
                Label("Stop", systemImage: "stop.circle.fill")
                    .font(.headline)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
        case .saving:
            ProgressView("Saving")
                .tint(.white)
                .foregroundStyle(.white)
        }
    }

    private func countdown(_ seconds: Int) -> some View {
        VStack(spacing: 0) {
            Text("\(seconds)")
                .font(.system(size: 140, weight: .bold, design: .rounded))
                .contentTransition(.numericText(countsDown: true))
            if !isResearchMode {
                Text("Get in position")
                    .font(.title3.weight(.semibold))
                    .fontDesign(.rounded)
            }
        }
        .foregroundStyle(.white)
        .shadow(radius: 8)
        .animation(.snappy, value: seconds)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }
}

// The views below read `snapshot`, which changes on every pose result. Keeping those reads out of `LiveView`
// stops the controls and the settings menu from rebuilding about 30 times a second, which made the menu drop taps.

private struct LiveSkeleton: View {
    let model: LiveViewModel
    let isResearchMode: Bool

    var body: some View {
        SkeletonOverlay(
            pose: model.snapshot.pose,
            rotationAngle: model.snapshot.rotationAngle,
            layer: model.previewLayer,
            color: isResearchMode ? .green : Theme.teal,
            highlight: model.repFeedback?.cue == nil ? nil : isResearchMode ? .red : Theme.coral
        )
    }
}

private struct LiveTopBar: View {
    let model: LiveViewModel

    var body: some View {
        HStack(alignment: .top) {
            MetricsHUD(snapshot: model.snapshot)
            Spacer()
            VStack(spacing: 0) {
                Text("\(model.snapshot.repCount)")
                    .font(.system(size: 56, weight: .bold, design: .rounded).monospacedDigit())
                Text("reps")
                    .font(.caption)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
        }
    }
}
