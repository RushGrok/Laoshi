import Foundation
import os
import Synchronization

#if !targetEnvironment(simulator)
import MLX
import MLXLLM
import MLXLMCommon
#endif

enum MLXLLMServiceError: Error, LocalizedError, Equatable {
    case simulatorUnsupported
    case modelNotLoaded
    case cancelled

    var errorDescription: String? {
        switch self {
        case .simulatorUnsupported:
            "MLX needs a real iPhone or iPad GPU. The simulator uses the mock runtime."
        case .modelNotLoaded:
            "Load a Qwen model before generating."
        case .cancelled:
            "Generation was cancelled."
        }
    }
}

/// Snapshot of the last MLX generation, including peak memory.
struct MLXGenerationReport: Equatable, Sendable {
    var model: ModelChoice?
    var timeToFirstToken: Duration?
    var tokensPerSecond: Double
    var tokenCount: Int
    var peakMemoryBytes: UInt64
}

/// On-device MLX runtime. Loads from a ``ModelLocator`` directory and streams
/// tokens from a prompt that already contains the Qwen chat template.
final class MLXLLMService: LLMService, Sendable {
    private struct State: Sendable {
        var loadedModel: ModelChoice?
        var requestedModel: ModelChoice = .default
        var isCancelled = false
        var lastReport = MLXGenerationReport(
            model: nil,
            timeToFirstToken: nil,
            tokensPerSecond: 0,
            tokenCount: 0,
            peakMemoryBytes: 0
        )
        var peakMemoryBytes: UInt64 = 0
    }

    private let locator: any ModelLocator
    private let sampling: SamplingConfiguration
    private let state = Mutex(State())
    private let logger = Logger(subsystem: "com.example.laoshi", category: "llm")

    #if !targetEnvironment(simulator)
    private let containerBox = Mutex<ModelContainer?>(nil)
    private let generationTaskBox = Mutex<Task<Void, Never>?>(nil)
    #endif

    init(
        locator: any ModelLocator,
        sampling: SamplingConfiguration = .tutoring
    ) {
        self.locator = locator
        self.sampling = sampling.clamped()
    }

    var loadedModel: ModelChoice? {
        state.withLock { $0.loadedModel }
    }

    var lastReport: MLXGenerationReport {
        state.withLock { $0.lastReport }
    }

    var peakMemoryBytes: UInt64 {
        state.withLock { $0.peakMemoryBytes }
    }

    func load(model: ModelChoice) async throws {
        state.withLock { $0.requestedModel = model }
        #if targetEnvironment(simulator)
        _ = model
        throw MLXLLMServiceError.simulatorUnsupported
        #else
        Memory.cacheLimit = 20 * 1024 * 1024
        Memory.peakMemory = 0

        let ready0_5B = await locator.isReady(.qwen0_5B)
        let ready1_5B = await locator.isReady(.qwen1_5B)
        var decision = ModelFallback.decide(
            requested: model,
            availableMemoryBytes: ProcessMemory.availableBytes(),
            ready0_5B: ready0_5B,
            ready1_5B: ready1_5B
        )
        logger.info(
            "Model fallback decision requested=\(model.rawValue, privacy: .public) chosen=\(decision.choice.rawValue, privacy: .public) reason=\(decision.reason.rawValue, privacy: .public)"
        )

        do {
            try await loadExact(decision.choice)
        } catch {
            if decision.choice == .qwen1_5B {
                logger.error("1.5B load failed, falling back to 0.5B: \(error.localizedDescription, privacy: .public)")
                decision = ModelFallback.decide(
                    requested: model,
                    availableMemoryBytes: ProcessMemory.availableBytes(),
                    ready0_5B: ready0_5B,
                    ready1_5B: ready1_5B,
                    loadFailed: .qwen1_5B
                )
                try await loadExact(decision.choice)
            } else {
                throw error
            }
        }
        #endif
    }

    func unload() async {
        cancel()
        #if !targetEnvironment(simulator)
        if let task = generationTaskBox.withLock({ $0 }) {
            await task.value
        }
        containerBox.withLock { $0 = nil }
        Memory.clearCache()
        #endif
        state.withLock { state in
            state.loadedModel = nil
            state.isCancelled = true
        }
        logger.info("Unloaded MLX model")
    }

    func generate(prompt: String) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            state.withLock { $0.isCancelled = false }
            let task = Task {
                do {
                    try await self.runGeneration(prompt: prompt, continuation: continuation)
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { termination in
                // A normal finish must not cancel a later reply. Only this
                // stream's task is cancelled, and only when the reader stopped.
                if GenerationStreamTermination.shouldCancelOwnTask(termination) {
                    task.cancel()
                }
            }
            _ = task
        }
    }

    func cancel() {
        state.withLock { $0.isCancelled = true }
        #if !targetEnvironment(simulator)
        generationTaskBox.withLock { task in
            task?.cancel()
        }
        #endif
    }

    private var isCancelled: Bool {
        state.withLock { $0.isCancelled }
    }

    #if !targetEnvironment(simulator)
    private func loadExact(_ choice: ModelChoice) async throws {
        if loadedModel == choice, containerBox.withLock({ $0 }) != nil {
            return
        }

        await unloadKeepingCancellationFlag()

        let directory = try await locator.localModelDirectory(for: choice)
        logger.info("Loading \(choice.huggingFaceRepoID, privacy: .public) from \(directory.path, privacy: .public)")

        // Importing MLXLLM registers the Qwen factory. Directory configs do not download.
        _ = MLXLLM.LLMModelFactory.shared
        let configuration = ModelConfiguration(
            directory: directory,
            extraEOSTokens: StopTokenHandling.extraEOSTokens
        )
        let container = try await LLMModelFactory.shared.loadContainer(
            from: UnusedModelDownloader(),
            using: HuggingFaceTokenizerLoader(),
            configuration: configuration
        )
        try Task.checkCancellation()

        containerBox.withLock { $0 = container }
        let peak = max(UInt64(Memory.peakMemory), ProcessMemory.footprintBytes())
        state.withLock { state in
            state.loadedModel = choice
            state.isCancelled = false
            state.peakMemoryBytes = peak
        }
        logger.info(
            "Loaded \(choice.rawValue, privacy: .public) peakMemoryBytes=\(peak, privacy: .public)"
        )
    }

    private func unloadKeepingCancellationFlag() async {
        if let task = generationTaskBox.withLock({ $0 }) {
            task.cancel()
            await task.value
        }
        containerBox.withLock { $0 = nil }
        Memory.clearCache()
        state.withLock { $0.loadedModel = nil }
    }

    private func runGeneration(
        prompt: String,
        continuation: AsyncThrowingStream<String, Error>.Continuation
    ) async throws {
        if containerBox.withLock({ $0 }) == nil {
            let requested = state.withLock { $0.requestedModel }
            try await load(model: requested)
        }
        guard let container = containerBox.withLock({ $0 }) else {
            throw MLXLLMServiceError.modelNotLoaded
        }

        Memory.peakMemory = 0
        let started = ContinuousClock.now
        var firstTokenAt: ContinuousClock.Instant?
        var completion: GenerateCompletionInfo?

        // Feed the already-rendered Qwen template. Do not apply a second chat template.
        let session = try await container.perform { context -> (
            AsyncStream<Generation>,
            Task<Void, Never>
        ) in
            let tokens = context.tokenizer.encode(text: prompt, addSpecialTokens: false)
            let input = LMInput(tokens: MLXArray(tokens))
            let parameters = GenerateParameters(
                maxTokens: self.sampling.maxTokens,
                temperature: self.sampling.temperature,
                topP: self.sampling.topP,
                repetitionPenalty: self.sampling.repetitionPenalty,
                repetitionContextSize: self.sampling.repetitionContextSize
            )
            let iterator = try TokenIterator(
                input: input,
                model: context.model,
                parameters: parameters
            )
            return generateTask(
                promptTokenCount: tokens.count,
                modelConfiguration: context.configuration,
                tokenizer: context.tokenizer,
                iterator: iterator
            )
        }

        let stream = session.0
        let generationTask = session.1
        generationTaskBox.withLock { $0 = generationTask }

        await withTaskCancellationHandler {
            for await event in stream {
                if Task.isCancelled || self.isCancelled {
                    generationTask.cancel()
                    break
                }
                switch event {
                case .chunk(let text):
                    let cleaned = StopTokenHandling.strippingStopTokens(from: text)
                    if cleaned.isEmpty { continue }
                    if firstTokenAt == nil {
                        firstTokenAt = .now
                    }
                    continuation.yield(cleaned)
                case .info(let info):
                    completion = info
                default:
                    break
                }
            }
        } onCancel: {
            generationTask.cancel()
        }

        await generationTask.value
        generationTaskBox.withLock { $0 = nil }

        if Task.isCancelled || isCancelled {
            logger.info("Generation cancelled")
        }

        // TTFT stays on our clock. Token count, prompt time, and tok/s come from MLX.
        let ttft = firstTokenAt.map { started.duration(to: $0) }
        let tokenCount = completion?.generationTokenCount ?? 0
        let tps = completion?.tokensPerSecond ?? 0
        let promptTime = completion?.promptTime ?? 0
        let peak = max(UInt64(Memory.peakMemory), ProcessMemory.footprintBytes())
        let report = MLXGenerationReport(
            model: loadedModel,
            timeToFirstToken: ttft,
            tokensPerSecond: tps,
            tokenCount: tokenCount,
            peakMemoryBytes: peak
        )
        logger.info(
            "MLX completion promptTime=\(promptTime, privacy: .public)s tokens=\(tokenCount, privacy: .public) tokPerSec=\(tps, privacy: .public)"
        )
        state.withLock { state in
            state.lastReport = report
            state.peakMemoryBytes = peak
        }
        logger.info(
            "Generation finished model=\(self.loadedModel?.rawValue ?? "none", privacy: .public) ttftMs=\((ttft?.milliseconds ?? 0), privacy: .public) tokPerSec=\(tps, privacy: .public) tokens=\(tokenCount, privacy: .public) peakMemoryBytes=\(peak, privacy: .public)"
        )
    }
    #else
    private func runGeneration(
        prompt: String,
        continuation: AsyncThrowingStream<String, Error>.Continuation
    ) async throws {
        _ = prompt
        _ = continuation
        throw MLXLLMServiceError.simulatorUnsupported
    }
    #endif
}

/// Stream termination policy. A finished reply must not cancel the next one.
enum GenerationStreamTermination {
    static func shouldCancelOwnTask(
        _ termination: AsyncThrowingStream<String, Error>.Continuation.Termination
    ) -> Bool {
        if case .cancelled = termination {
            return true
        }
        return false
    }
}
