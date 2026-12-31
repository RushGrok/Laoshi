import Foundation
import MLX
import MLXLLM
import MLXLMCommon
import Synchronization

/// MLX-backed runtime. Downloads Hugging Face weights into the Hub cache and
/// runs Qwen on the device GPU. Do not call `load` or `generate` in the simulator.
final class MLXModelRuntime: ModelRuntime, Sendable {
    private struct State: Sendable {
        var container: ModelContainer?
        var loadedModel: ModelChoice?
        var lastLoadTime: TimeInterval = 0
        var isCancelled = false
    }

    private let state = Mutex(State())

    func load(
        model: ModelChoice,
        progress: @escaping @Sendable (ModelLoadProgress) -> Void
    ) async throws -> TimeInterval {
        guard LLMRuntimeAvailability.isSupported else {
            throw ModelRuntimeError.simulatorUnsupported
        }

        if let loaded = state.withLock({ $0.loadedModel }), loaded == model {
            return state.withLock { $0.lastLoadTime }
        }

        state.withLock { $0.isCancelled = false }
        Memory.cacheLimit = 20 * 1024 * 1024

        let started = ContinuousClock.now
        let configuration = ModelConfiguration(
            id: model.huggingFaceID,
            defaultPrompt: GenerationRequest.runtimeTest.userPrompt,
            extraEOSTokens: ["<|im_end|>"]
        )

        let loaded = try await loadModelContainer(
            from: HuggingFaceHubDownloader(),
            using: HuggingFaceTokenizerLoader(),
            configuration: configuration,
            progress: LoadProgressHandlers(
                download: { downloadProgress in
                    progress(
                        ModelLoadProgress(
                            phase: .downloading,
                            fractionCompleted: downloadProgress.fractionCompleted
                        )
                    )
                },
                weights: { weightProgress in
                    progress(
                        ModelLoadProgress(
                            phase: .loadingWeights,
                            fractionCompleted: weightProgress.fractionCompleted
                        )
                    )
                }
            )
        )

        try Task.checkCancellation()
        if isCancelled {
            throw ModelRuntimeError.cancelled
        }

        let loadTime = started.duration(to: .now).timeInterval
        state.withLock { state in
            state.container = loaded
            state.loadedModel = model
            state.lastLoadTime = loadTime
        }
        return loadTime
    }

    func generate(
        _ request: GenerationRequest,
        onChunk: @escaping @Sendable (String) -> Void
    ) async throws -> (text: String, metrics: GenerationMetrics) {
        guard LLMRuntimeAvailability.isSupported else {
            throw ModelRuntimeError.simulatorUnsupported
        }

        let snapshot = state.withLock { state -> (ModelContainer, TimeInterval)? in
            guard let container = state.container else { return nil }
            return (container, state.lastLoadTime)
        }
        guard let (container, loadTime) = snapshot else {
            throw ModelRuntimeError.modelNotLoaded
        }

        state.withLock { $0.isCancelled = false }

        let session = ChatSession(
            container,
            instructions: request.systemPrompt,
            generateParameters: GenerateParameters(
                maxTokens: request.maxTokens,
                temperature: 0.6
            )
        )

        let started = ContinuousClock.now
        var firstTokenAt: ContinuousClock.Instant?
        var output = ""
        var completion: GenerateCompletionInfo?

        for try await event in session.streamDetails(to: request.userPrompt) {
            try Task.checkCancellation()
            if isCancelled {
                throw ModelRuntimeError.cancelled
            }

            switch event {
            case .chunk(let chunk):
                if firstTokenAt == nil {
                    firstTokenAt = .now
                }
                output += chunk
                onChunk(chunk)
            case .info(let info):
                completion = info
            default:
                break
            }
        }

        let timeToFirstToken: TimeInterval
        if let firstTokenAt {
            timeToFirstToken = started.duration(to: firstTokenAt).timeInterval
        } else if let completion {
            timeToFirstToken = completion.promptTime
        } else {
            timeToFirstToken = started.duration(to: .now).timeInterval
        }

        let tokensGenerated = completion?.generationTokenCount ?? 0
        let tokensPerSecond: Double
        if let completion, completion.generateTime > 0 {
            tokensPerSecond = completion.tokensPerSecond
        } else if tokensGenerated > 0 {
            let elapsed = started.duration(to: .now).timeInterval
            tokensPerSecond = elapsed > 0 ? Double(tokensGenerated) / elapsed : 0
        } else {
            tokensPerSecond = 0
        }

        return (
            output,
            GenerationMetrics(
                loadTime: loadTime,
                timeToFirstToken: timeToFirstToken,
                tokensGenerated: tokensGenerated,
                tokensPerSecond: tokensPerSecond
            )
        )
    }

    func unload() async {
        state.withLock { state in
            state.container = nil
            state.loadedModel = nil
            state.lastLoadTime = 0
            state.isCancelled = true
        }
    }

    func cancel() {
        state.withLock { $0.isCancelled = true }
    }

    private var isCancelled: Bool {
        state.withLock { $0.isCancelled }
    }
}

private extension Duration {
    var timeInterval: TimeInterval {
        let components = self.components
        return TimeInterval(components.seconds) + TimeInterval(components.attoseconds) / 1e18
    }
}
