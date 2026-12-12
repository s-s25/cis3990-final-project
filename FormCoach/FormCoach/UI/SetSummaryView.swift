import FormCoachCore
import SwiftUI

/// The end-of-set sheet. `SetRecap` does the counting; this only lays it out.
struct SetSummaryView: View {
    let recap: SetRecap
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    stats
                    headline
                    if !recap.reps.isEmpty {
                        repList
                    }
                }
                .padding()
            }
            .navigationTitle("\(recap.exercise.displayName) Set")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .fontDesign(.rounded)
        .tint(Theme.teal)
        .presentationDetents([.medium, .large])
        .presentationBackground(Theme.sheet)
    }

    private var stats: some View {
        HStack(spacing: 10) {
            StatTile(value: "\(recap.reps.count)", label: recap.reps.count == 1 ? "Rep" : "Reps")
            StatTile(value: recap.seconds.clockText, label: "Time")
            StatTile(
                value: recap.reps.isEmpty ? "–" : "\(recap.cleanReps)",
                label: "Good form",
                color: recap.cleanReps > 0 ? Theme.teal : .white
            )
        }
    }

    @ViewBuilder
    private var headline: some View {
        if recap.reps.isEmpty {
            HeadlineCard(
                symbol: "person.fill.viewfinder",
                color: Theme.amber,
                title: "No reps counted",
                detail: "Check that your whole body is in frame, and move through the full range of each rep."
            )
        } else if let issue = recap.mostCommon {
            HeadlineCard(
                symbol: "lightbulb.fill",
                color: Theme.coral,
                title: issue.error.displayName,
                subtitle: "Most common issue, on \(issue.reps) of \(recap.reps.count) reps",
                detail: issue.tip
            )
        } else if recap.uncheckedReps == recap.reps.count {
            HeadlineCard(
                symbol: "questionmark.circle.fill",
                color: Theme.amber,
                title: "Form not checked",
                detail: "Your joints weren't clear enough to judge. Step back so your whole body is in frame."
            )
        } else {
            HeadlineCard(
                symbol: "checkmark.seal.fill",
                color: Theme.teal,
                title: "No issues found",
                detail: recap.uncheckedReps == 0
                    ? "Every rep looked good. Keep it up."
                    : "Every rep that could be checked looked good."
            )
        }
    }

    private var repList: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Reps")
                .font(.headline)
                .padding(.bottom, 8)
            ForEach(recap.reps) { rep in
                RepRow(rep: rep)
                if rep.id != recap.reps.last?.id {
                    Divider().overlay(.white.opacity(0.1))
                }
            }
            Text("Cues during the set came from the \(recap.source.displayName.lowercased()).")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, 10)
        }
        .padding()
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct StatTile: View {
    let value: String
    let label: String
    var color: Color = .white

    var body: some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.title.bold().monospacedDigit())
                .foregroundStyle(color)
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

private struct HeadlineCard: View {
    let symbol: String
    let color: Color
    let title: String
    var subtitle: String?
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.title)
                .foregroundStyle(color)
                .frame(width: 36)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.title3.bold())
                if let subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Text(detail)
                    .font(.body)
                    .padding(.top, 2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding()
        .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(color.opacity(0.35)))
        .accessibilityElement(children: .combine)
    }
}

/// One rep: what the source that gave the cues found, then the other source when it ran.
private struct RepRow: View {
    let rep: SetRecap.Rep

    private struct Finding: Identifiable {
        var source: FeedbackSource
        var errors: [FormError]?
        var id: FeedbackSource { source }
    }

    /// The source the headline counted comes first.
    private var findings: [Finding] {
        let rules = Finding(source: .rules, errors: rep.rules)
        guard let model = rep.model else { return [rules] }
        let modelFinding = Finding(source: .model, errors: model)
        return rep.source == .model ? [modelFinding, rules] : [rules, modelFinding]
    }

    private var symbol: (name: String, color: Color) {
        switch rep.errors {
        case nil: ("questionmark.circle.fill", .gray)
        case let errors? where errors.isEmpty: ("checkmark.circle.fill", Theme.teal)
        default: ("exclamationmark.circle.fill", Theme.coral)
        }
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: symbol.name)
                .foregroundStyle(symbol.color)
                .font(.title3)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Rep \(rep.number)")
                        .font(.headline)
                    Spacer()
                    Text(String(format: "%.1f s", rep.seconds))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                ForEach(findings) { finding in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Label(finding.source.displayName, systemImage: finding.source.symbolName)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 64, alignment: .leading)
                        Text(Self.describe(finding.errors))
                            .font(finding.source == rep.source ? .subheadline : .caption)
                            .foregroundStyle(finding.source == rep.source ? .primary : .secondary)
                    }
                }
            }
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "Rep \(rep.number). "
                + findings.map { "\($0.source.displayName): \(Self.describe($0.errors))" }.joined(separator: ". ")
        )
    }

    private static func describe(_ errors: [FormError]?) -> String {
        guard let errors else { return "Couldn't check" }
        return errors.isEmpty ? "Good form" : errors.map(\.displayName).joined(separator: ", ")
    }
}
