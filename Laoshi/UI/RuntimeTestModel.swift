import Foundation
import Observation

@MainActor
@Observable
final class RuntimeTestModel {
    var isRunning = false
    var statusText = ""
    var progressFraction = 0.0
    var output = ""
    var metrics: GenerationMetrics?
    var errorMessage: String?

    private let runtime: any ModelRuntime

    init(runtime: any ModelRuntime = ModelRuntimeFactory.make()) {
        self.runtime = runtime
    }

    func run() async {
        guard LLMRuntimeAvailability.isSupported else {
            errorMessage = LLMRuntimeAvailability.unsupportedMessage
            return
        }
        guard !isRunning else { return }

        isRunning = true
        errorMessage = nil
        output = ""
        metrics = nil
        progressFraction = 0
        statusText = "Preparing the model…"

        do {
            _ = try await runtime.load(model: .runtimeTest) { [weak self] progress in
                Task { @MainActor in
                    self?.apply(progress)
                }
            }
            statusText = "Teacher Colton is answering…"
            progressFraction = 1

            let result = try await runtime.generate(GenerationRequest.runtimeTest) { [weak self] chunk in
                Task { @MainActor in
                    self?.output += chunk
                }
            }
            if output.isEmpty {
                output = result.text
            }
            metrics = result.metrics
            statusText = "Done."
        } catch {
            errorMessage = error.localizedDescription
            statusText = "Stopped."
        }

        isRunning = false
    }

    private func apply(_ progress: ModelLoadProgress) {
        progressFraction = progress.fractionCompleted
        switch progress.phase {
        case .downloading:
            statusText = "Downloading model \(progress.percentText)"
        case .loadingWeights:
            statusText = "Loading weights \(progress.percentText)"
        }
    }
}
