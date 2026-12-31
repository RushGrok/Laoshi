import SwiftUI

struct RuntimeTestView: View {
    @State private var model = RuntimeTestModel()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                promptCard
                actionArea
                if let metrics = model.metrics {
                    metricsCard(metrics)
                }
                if !model.output.isEmpty {
                    outputCard
                }
                if let errorMessage = model.errorMessage {
                    errorCard(errorMessage)
                }
            }
            .padding(20)
        }
        .background(background.ignoresSafeArea())
        .navigationTitle("Runtime test")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var background: some View {
        LinearGradient(
            colors: [
                Color(red: 0.73, green: 0.87, blue: 0.97),
                Color(red: 0.86, green: 0.93, blue: 0.99),
                Color(red: 0.95, green: 0.97, blue: 1.00)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Teacher Colton on device")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Color(red: 0.16, green: 0.24, blue: 0.38))
            Text(ModelChoice.runtimeTest.displayName)
                .font(.subheadline)
                .foregroundStyle(Color(red: 0.28, green: 0.40, blue: 0.56))
            Text(ModelChoice.runtimeTest.huggingFaceID)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var promptCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            labeledText("System", GenerationRequest.runtimeTest.systemPrompt)
            labeledText("Prompt", GenerationRequest.runtimeTest.userPrompt)
        }
        .padding(16)
        .background(.white.opacity(0.78), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func labeledText(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color(red: 0.28, green: 0.40, blue: 0.56))
            Text(value)
                .font(.subheadline)
                .foregroundStyle(Color(red: 0.14, green: 0.22, blue: 0.34))
        }
    }

    @ViewBuilder
    private var actionArea: some View {
        if !LLMRuntimeAvailability.isSupported {
            VStack(alignment: .leading, spacing: 8) {
                Label(LLMRuntimeAvailability.unsupportedTitle, systemImage: "iphone")
                    .font(.headline)
                    .foregroundStyle(Color(red: 0.16, green: 0.24, blue: 0.38))
                Text(LLMRuntimeAvailability.unsupportedMessage)
                    .font(.subheadline)
                    .foregroundStyle(Color(red: 0.28, green: 0.40, blue: 0.56))
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(0.78), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Button {
                    Task { await model.run() }
                } label: {
                    Text(model.isRunning ? "Running…" : "Ask Teacher Colton")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.isRunning)
                .tint(Color(red: 0.22, green: 0.38, blue: 0.58))

                if model.isRunning {
                    ProgressView(value: model.progressFraction)
                    Text(model.statusText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else if !model.statusText.isEmpty {
                    Text(model.statusText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Text("The first run downloads about 280 MB from Hugging Face and needs a network connection.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func metricsCard(_ metrics: GenerationMetrics) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Speed")
                .font(.headline)
                .foregroundStyle(Color(red: 0.16, green: 0.24, blue: 0.38))
            metricRow("Load time", formatSeconds(metrics.loadTime))
            metricRow("Time to first token", formatSeconds(metrics.timeToFirstToken))
            metricRow("Tokens generated", "\(metrics.tokensGenerated)")
            metricRow("Tokens / sec", String(format: "%.1f", metrics.tokensPerSecond))
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.78), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func metricRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.body.monospacedDigit().weight(.semibold))
                .foregroundStyle(Color(red: 0.14, green: 0.22, blue: 0.34))
        }
        .font(.subheadline)
    }

    private var outputCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Teacher Colton")
                .font(.headline)
                .foregroundStyle(Color(red: 0.16, green: 0.24, blue: 0.38))
            Text(model.output)
                .font(.body)
                .foregroundStyle(Color(red: 0.14, green: 0.22, blue: 0.34))
                .textSelection(.enabled)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.78), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func errorCard(_ message: String) -> some View {
        Text(message)
            .font(.subheadline)
            .foregroundStyle(.red)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(0.78), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func formatSeconds(_ value: TimeInterval) -> String {
        String(format: "%.2f s", value)
    }
}

#Preview {
    NavigationStack {
        RuntimeTestView()
    }
}
