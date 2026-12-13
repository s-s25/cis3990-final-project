import FormCoachCore
import SwiftUI

struct SetSetupSheet: View {
    @Bindable var model: LiveViewModel
    let onStart: () -> Void
    @Environment(\.dismiss) private var dismiss

    private var canStart: Bool {
        let hasParticipant = !model.setup.participantId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let errors = FormError.errors(for: model.exercise).filter(model.setup.intendedErrors.contains)
        return hasParticipant && (model.setup.intent != .deliberate || !errors.isEmpty)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Participant ID, e.g. P03", text: $model.setup.participantId)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                } header: {
                    Text("Participant")
                } footer: {
                    Text("Use a pseudonym. Don't enter a name.")
                }

                Section("Set") {
                    LabeledContent("Exercise", value: model.exercise.displayName)
                    LabeledContent("View", value: model.view.displayName)
                    Picker("Instruction", selection: $model.setup.intent) {
                        ForEach(SetIntent.allCases) { Text($0.displayName).tag($0) }
                    }
                }

                if model.setup.intent == .deliberate {
                    Section("Intended errors") {
                        ForEach(FormError.errors(for: model.exercise)) { error in
                            Toggle(error.displayName, isOn: binding(for: error))
                        }
                    }
                }

                Section {
                    Toggle("Save video", isOn: $model.setup.saveVideo)
                } footer: {
                    Text("Only turn this on if the participant agreed to video for labeling. Landmarks are always saved.")
                }

                Section {
                    Toggle("Coach during this set", isOn: $model.setup.coachDuringSet)
                } footer: {
                    Text("Leave off for participant data. Spoken cues change how people move. The rules and the trained model still run and are saved either way.")
                }
            }
            .navigationTitle("New Set")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Start") {
                        dismiss()
                        onStart()
                    }
                    .disabled(!canStart)
                }
            }
        }
    }

    private func binding(for error: FormError) -> Binding<Bool> {
        Binding {
            model.setup.intendedErrors.contains(error)
        } set: { isOn in
            if isOn {
                model.setup.intendedErrors.insert(error)
            } else {
                model.setup.intendedErrors.remove(error)
            }
        }
    }
}
