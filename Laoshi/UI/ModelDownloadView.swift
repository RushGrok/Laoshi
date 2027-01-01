import SwiftUI

struct ModelDownloadView: View {
    @Bindable var controller: ModelDownloadController

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Getting Teacher Colton ready")
                .font(.headline)
                .foregroundStyle(Color(red: 0.16, green: 0.24, blue: 0.38))

            Text(controller.chosenModel.displayName)
                .font(.subheadline)
                .foregroundStyle(Color(red: 0.28, green: 0.40, blue: 0.56))

            Text("About \(controller.chosenModel.sizeDescription). Downloads once, then stays on this device.")
                .font(.caption)
                .foregroundStyle(.secondary)

            if controller.recommendsSmallModel {
                Text("This device has about 4 GB of memory. The 0.5B model is smaller and faster here.")
                    .font(.caption)
                    .foregroundStyle(Color(red: 0.28, green: 0.40, blue: 0.56))
            }

            HStack {
                modelButton(.qwen0_5B, title: "0.5B · smaller")
                modelButton(.qwen1_5B, title: "1.5B · default")
            }

            if controller.isPreparing || controller.state(for: controller.chosenModel) == .downloading || controller.state(for: controller.chosenModel) == .verifying || controller.progress.bytesTotal == 0 && controller.errorMessage == nil {
                ProgressView(value: controller.progress.fractionCompleted)
                Text(statusLine)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text("\(controller.progress.sizeText) · \(controller.progress.timeLeftText)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Color(red: 0.28, green: 0.40, blue: 0.56))
            }

            if let active = controller.activeModel, active != controller.chosenModel {
                Text("Using \(active.shortName) for now, because \(controller.chosenModel.shortName) is not ready yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let errorMessage = controller.errorMessage {
                Text(errorMessage)
                    .font(.subheadline)
                    .foregroundStyle(.red)
                Button("Retry") {
                    Task { await controller.prepareChosenModel() }
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(red: 0.22, green: 0.38, blue: 0.58))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.84), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityIdentifier("model-download")
    }

    private var statusLine: String {
        switch controller.state(for: controller.chosenModel) {
        case .verifying:
            "Checking the download…"
        case .downloading:
            "Downloading \(controller.progress.percentText)"
        default:
            controller.isPreparing ? "Preparing the model…" : ""
        }
    }

    private func modelButton(_ choice: ModelChoice, title: String) -> some View {
        Button(title) {
            Task { await controller.choose(choice) }
        }
        .buttonStyle(.bordered)
        .tint(controller.chosenModel == choice ? Color(red: 0.22, green: 0.38, blue: 0.58) : .secondary)
        .disabled(controller.isPreparing && controller.chosenModel == choice)
    }
}
