import FormCoachCore
import SwiftUI

struct MetricsHUD: View {
    let snapshot: LiveSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            row("FPS", String(format: "%.1f", snapshot.fps))
            row("Inference", String(format: "%.1f ms", snapshot.inferenceMs))
            row("Confidence", snapshot.pose == nil ? "no pose" : String(format: "%.2f", snapshot.confidence))
            row("Thermal", snapshot.thermal)
            row("Signal", snapshot.signal.map { String(format: "%.2f", $0) } ?? "–")
            row("Progress", String(format: "%.2f", snapshot.progress))
            row("Phase", snapshot.phase.rawValue)
            row("Feedback", snapshot.feedbackLatencyMs.map { String(format: "%.0f ms", $0) } ?? "–")
            row("Model", snapshot.modelLatencyMs.map { String(format: "%.1f ms", $0) } ?? "–")
        }
        .font(.caption.monospaced())
        .foregroundStyle(.white)
        .padding(8)
        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Text(title).foregroundStyle(.white.opacity(0.7))
            Spacer(minLength: 8)
            Text(value)
        }
        .lineLimit(1)
        .frame(width: 170)
    }
}
