import FormCoachCore
import SwiftUI

struct LiveView: View {
    @State private var model = LiveViewModel()
    @State private var isShowingSetup = false
    @State private var isShowingRecordings = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CameraPreview(layer: model.previewLayer)
                .ignoresSafeArea()
            SkeletonOverlay(
                pose: model.snapshot.pose,
                rotationAngle: model.snapshot.rotationAngle,
                layer: model.previewLayer
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack(spacing: 8) {
                topBar
                messages
                Spacer()
                controls
            }
            .padding(12)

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
    }

    private var topBar: some View {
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

    @ViewBuilder
    private var messages: some View {
        if let error = model.errorMessage {
            banner(error, color: .red)
        } else if let status = model.statusMessage {
            banner(status, color: .blue)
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
            Picker("Camera", selection: $model.cameraPosition) {
                ForEach(CameraPosition.allCases) { Text($0.displayName).tag($0) }
            }
            .pickerStyle(.menu)
            Picker("Pose model", selection: $model.model) {
                ForEach(PoseModel.allCases) { Text($0.displayName).tag($0) }
            }
            .pickerStyle(.menu)
            Picker("Processor", selection: $model.accelerator) {
                ForEach(PoseAccelerator.allCases) { Text($0.displayName).tag($0) }
            }
            .pickerStyle(.menu)
            if model.view == .front {
                Picker("Front signal", selection: $model.frontVariant) {
                    ForEach(FrontSignalVariant.allCases) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.menu)
            }
            Button("Reset Count", systemImage: "arrow.counterclockwise") {
                model.resetCount()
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
        Text("\(seconds)")
            .font(.system(size: 140, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .shadow(radius: 8)
            .allowsHitTesting(false)
    }
}
