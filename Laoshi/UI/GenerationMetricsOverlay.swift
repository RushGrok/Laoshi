import SwiftUI

struct GenerationMetricsOverlay: View {
    let metrics: GenerationMetricsSnapshot
    let isGenerating: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("TTFT  \(ttftText)")
            Text("TPS   \(tpsText)")
            Text("TOK   \(metrics.tokenCount)")
        }
        .font(.caption.monospaced())
        .foregroundStyle(Color(red: 0.12, green: 0.20, blue: 0.32))
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.white.opacity(0.88), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(.white.opacity(0.95), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Generation metrics")
        .accessibilityValue("\(ttftText), \(tpsText)")
    }

    private var ttftText: String {
        guard let ttft = metrics.timeToFirstToken else {
            return isGenerating ? "…" : "—"
        }
        return String(format: "%.0f ms", ttft.milliseconds)
    }

    private var tpsText: String {
        guard metrics.tokenCount >= 2 else {
            return isGenerating ? "…" : "—"
        }
        return String(format: "%.1f tok/s", metrics.tokensPerSecond)
    }
}
