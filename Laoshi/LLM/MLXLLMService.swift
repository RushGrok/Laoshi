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
    case runtime(String)

    var errorDescription: String? {
        switch self {
        case .simulatorUnsupported:
            "MLX needs a real iPhone or iPad GPU. The simulator uses the mock runtime."
        case .modelNotLoaded:
            "Load a Qwen model before generating."
        case .cancelled:
            "Generation was cancelled."
        case .runtime(let message):
            message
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
    var cachedPromptTokenCount: Int
}

/// On-device MLX runtime. Loads from a ``ModelLocator`` directory and streams
/// tokens from a prompt that already contains the Qwen chat template.
final class MLXLLMService: LLMService, Sendable {
    private struct State: Sendable {
        var loadedModel: ModelChoice?
        var requestedModel: ModelChoice = .default
        var isCancelled = false
        var maxTokens: Int
        var cacheLimitBytes: Int
        var lastReport = MLXGenerationReport(
            model: nil,
            timeToFirstToken: nil,
            tokensPerSecond: 0,
            tokenCount: 0,
            peakMemoryBytes: 0,
            cachedPromptTokenCount: 0
        )
        var peakMemoryBytes: UInt64 = 0
    }

    private let locator: any ModelLocator
    private let sampling: SamplingConfiguration
    private let state: Mutex<State>
    private let logger = Logger(subsystem: "com.example.laoshi", category: "llm")

    #if !targetEnvironment(simulator)
    private let containerBox = Mutex<ModelContainer?>(nil)
    private let generationTaskBox = Mutex<Task<Void, Never>?>(nil)
    private let prefixBox = PrefixCacheBox()
    #endif

    init(
        locator: any ModelLocator,
        sampling: SamplingConfiguration = .tutoring
    ) {
        self.locator = locator
        let clamped = sampling.clamped()
        self.sampling = clamped
        self.state = Mutex(
            State(
                maxTokens: clamped.maxTokens,
                cacheLimitBytes: ThermalPowerPolicy.nominalCacheLimitBytes
            )
        )
        MLXErrorSafety.install()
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

    func applyRuntimeLimits(maxTokens: Int, cacheLimitBytes: Int) {
        state.withLock { state in
            state.maxTokens = max(1, maxTokens)
            state.cacheLimitBytes = max(1 * 1024 * 1024, cacheLimitBytes)
        }
        #if !targetEnvironment(simulator)
        Memory.cacheLimit = max(1 * 1024 * 1024, cacheLimitBytes)
        #endif
        logger.info(
            "Runtime limits maxTokens=\(maxTokens, privacy: .public) cacheLimitBytes=\(cacheLimitBytes, privacy: .public)"
        )
    }

    func load(model: ModelChoice) async throws {
        state.withLock { $0.requestedModel = model }
        #if targetEnvironment(simulator)
        _ = model
        throw MLXLLMServiceError.simulatorUnsupported
        #else
        MLXErrorSafety.install()
        _ = MLXErrorSafety.takeError()
        let cacheLimit = state.withLock { $0.cacheLimitBytes }
        Memory.cacheLimit = cacheLimit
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
        prefixBox.clear()
        Memory.clearCache()
        #endif
        state.withLock { state in
            state.loadedModel = nil
            state.isCancelled = true
        }
        logger.info("Unloaded MLX model")
        RuntimeSignpost.event("modelUnload")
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
            #if !targetEnvironment(simulator)
            generationTaskBox.withLock { $0 = task }
            #endif
            continuation.onTermination = { termination in
                // A normal finish must not cancel a later reply. Only this
                // stream's task is cancelled, and only when the reader stopped.
                if GenerationStreamTermination.shouldCancelOwnTask(termination) {
                    task.cancel()
                }
            }
        }
    }

    func cancel() {
        state.withLock { $0.isCancelled = true }
        #if !targetEnvironment(simulator)
        generationTaskBox.withLock { task in
            task?.cancel()
        }
        prefixBox.clear()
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

        let interval = RuntimeSignpost.begin("modelLoad")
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
        try throwIfMLXFailed()
        try Task.checkCancellation()

        containerBox.withLock { $0 = container }
        prefixBox.clear()
        let peak = max(UInt64(Memory.peakMemory), ProcessMemory.footprintBytes())
        state.withLock { state in
            state.loadedModel = choice
            state.isCancelled = false
            state.peakMemoryBytes = peak
        }
        RuntimeSignpost.end("modelLoad", interval)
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
        prefixBox.clear()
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
        _ = MLXErrorSafety.takeError()
        let started = ContinuousClock.now
        let maxTokens = state.withLock { $0.maxTokens }
        let interval = RuntimeSignpost.begin("generate")
        defer { generationTaskBox.withLock { $0 = nil } }

        // Feed the already-rendered Qwen template. Do not apply a second chat template.
        // Keep the KV cache after the reply so the next turn can skip the shared prefix.
        let outcome = try await container.perform { context -> GenerationRun in
            try self.generateKeepingCache(
                prompt: prompt,
                context: context,
                maxTokens: maxTokens,
                started: started,
                continuation: continuation
            )
        }
        try throwIfMLXFailed()

        if Task.isCancelled || isCancelled || outcome.cancelled {
            prefixBox.clear()
            logger.info("Generation cancelled")
        }

        RuntimeSignpost.end("generate", interval)

        let peak = max(UInt64(Memory.peakMemory), ProcessMemory.footprintBytes())
        let report = MLXGenerationReport(
            model: loadedModel,
            timeToFirstToken: outcome.timeToFirstToken,
            tokensPerSecond: outcome.tokensPerSecond,
            tokenCount: outcome.tokenCount,
            peakMemoryBytes: peak,
            cachedPromptTokenCount: outcome.cachedPromptTokenCount
        )
        logger.info(
            "MLX completion promptTime=\(outcome.promptTime, privacy: .public)s tokens=\(outcome.tokenCount, privacy: .public) tokPerSec=\(outcome.tokensPerSecond, privacy: .public) cachedPromptTokens=\(outcome.cachedPromptTokenCount, privacy: .public)"
        )
        state.withLock { state in
            state.lastReport = report
            state.peakMemoryBytes = peak
        }
        logger.info(
            "Generation finished model=\(self.loadedModel?.rawValue ?? "none", privacy: .public) ttftMs=\((outcome.timeToFirstToken?.milliseconds ?? 0), privacy: .public) tokPerSec=\(outcome.tokensPerSecond, privacy: .public) tokens=\(outcome.tokenCount, privacy: .public) peakMemoryBytes=\(peak, privacy: .public)"
        )
    }

    private func generateKeepingCache(
        prompt: String,
        context: ModelContext,
        maxTokens: Int,
        started: ContinuousClock.Instant,
        continuation: AsyncThrowingStream<String, Error>.Continuation
    ) throws -> GenerationRun {
        let tokens = context.tokenizer.encode(text: prompt, addSpecialTokens: false)
        let parameters = GenerateParameters(
            maxTokens: maxTokens,
            temperature: sampling.temperature,
            topP: sampling.topP,
            repetitionPenalty: sampling.repetitionPenalty,
            repetitionContextSize: sampling.repetitionContextSize
        )
        let prepared = preparePrefixCache(
            tokens: tokens,
            model: context.model,
            parameters: parameters
        )
        let input = LMInput(tokens: MLXArray(prepared.inputTokens))
        // TokenIterator.cache is internal, so keep the same cache objects we pass in.
        let liveCache = try prepared.cache ?? context.model.newCache(parameters: parameters)
        var iterator = try TokenIterator(
            input: input,
            model: context.model,
            cache: liveCache,
            parameters: parameters
        )

        var stopIDs = context.configuration.eosTokenIds
        if let eos = context.tokenizer.eosTokenId {
            stopIDs.insert(eos)
        }
        stopIDs.formUnion(
            StopTokenHandling.eosTokenIDs(tokenizerEOS: context.tokenizer.eosTokenId) {
                context.tokenizer.convertTokenToId($0)
            }
        )

        var detokenizer = context.tokenizer.makeStreamingDetokenizer()
        var generatedTokens: [Int] = []
        var firstTokenAt: ContinuousClock.Instant?
        let promptStarted = ContinuousClock.now
        var promptTime: TimeInterval = 0
        var cancelled = false

        while let token = iterator.next() {
            if promptTime == 0 {
                promptTime = promptStarted.duration(to: .now).seconds
            }
            if let message = MLXErrorSafety.takeError() {
                prefixBox.clear()
                logger.error("Generation stopped after MLX error: \(message, privacy: .public)")
                throw MLXLLMServiceError.runtime(message)
            }
            if Task.isCancelled || isCancelled {
                cancelled = true
                break
            }
            if token == context.tokenizer.unknownTokenId || stopIDs.contains(token) {
                break
            }
            generatedTokens.append(token)
            detokenizer.append(token: token)
            let reachedCap = generatedTokens.count >= maxTokens
            if let chunk = detokenizer.next() {
                let cleaned = StopTokenHandling.strippingStopTokens(from: chunk)
                if !cleaned.isEmpty {
                    if firstTokenAt == nil {
                        firstTokenAt = .now
                    }
                    continuation.yield(cleaned)
                }
            }
            if reachedCap {
                break
            }
        }
        if let message = MLXErrorSafety.takeError() {
            prefixBox.clear()
            logger.error("Generation stopped after MLX error: \(message, privacy: .public)")
            throw MLXLLMServiceError.runtime(message)
        }
        if let tail = detokenizer.finish() {
            let cleaned = StopTokenHandling.strippingStopTokens(from: tail)
            if !cleaned.isEmpty {
                if firstTokenAt == nil {
                    firstTokenAt = .now
                }
                continuation.yield(cleaned)
            }
        }

        let cache = liveCache
        let offset = cache.map(\.offset).min() ?? 0
        let ledger = cancelled
            ? []
            : PromptPrefixReuse.ledgerAfterGeneration(
                promptTokens: tokens,
                generatedTokens: generatedTokens,
                processedTokenCount: offset
            )
        let ttft = firstTokenAt.map { started.duration(to: $0) }
        let generateSeconds = firstTokenAt.map { $0.duration(to: .now).seconds } ?? 0
        let tps: Double
        if generatedTokens.count >= 2, generateSeconds > 0 {
            tps = Double(generatedTokens.count - 1) / generateSeconds
        } else {
            tps = 0
        }
        if cancelled || ledger.isEmpty {
            prefixBox.clear()
        } else {
            prefixBox.store(cache: cache, tokens: ledger)
        }
        return GenerationRun(
            cachedPromptTokenCount: prepared.cachedPromptTokenCount,
            timeToFirstToken: ttft,
            tokensPerSecond: tps,
            tokenCount: generatedTokens.count,
            promptTime: promptTime,
            cancelled: cancelled
        )
    }

    private func throwIfMLXFailed() throws {
        if let message = MLXErrorSafety.takeError() {
            prefixBox.clear()
            throw MLXLLMServiceError.runtime(message)
        }
    }

    private func preparePrefixCache(
        tokens: [Int],
        model: any LanguageModel,
        parameters: GenerateParameters
    ) -> (cache: [KVCache]?, inputTokens: [Int], cachedPromptTokenCount: Int) {
        if let cache = prefixBox.cache, !prefixBox.tokens.isEmpty {
            let offset = cache.map(\.offset).min() ?? 0
            let plan = PromptPrefixReuse.plan(
                cachedTokens: prefixBox.tokens,
                cacheOffset: offset,
                newTokens: tokens,
                cacheIsTrimmable: canTrimPromptCache(cache)
            )
            switch plan {
            case .rebuild:
                prefixBox.clear()
                logger.info("Prefix cache rebuild")
            case .reuse(let prefixLength, let trimCount, let remaining):
                if trimCount > 0 {
                    let trimmed = trimPromptCache(cache, numTokens: trimCount)
                    let newOffset = cache.map(\.offset).min() ?? 0
                    if trimmed != trimCount || newOffset != prefixLength {
                        prefixBox.clear()
                        logger.info("Prefix cache trim missed, rebuilding")
                    } else {
                        prefixBox.store(cache: cache, tokens: Array(tokens.prefix(prefixLength)))
                        logger.info(
                            "Prefix cache reuse prefix=\(prefixLength, privacy: .public) remaining=\(remaining.count, privacy: .public)"
                        )
                        RuntimeSignpost.event("prefixCacheReuse", "prefix=\(prefixLength)")
                        return (cache, remaining, prefixLength)
                    }
                } else {
                    prefixBox.store(cache: cache, tokens: Array(tokens.prefix(prefixLength)))
                    logger.info(
                        "Prefix cache reuse prefix=\(prefixLength, privacy: .public) remaining=\(remaining.count, privacy: .public)"
                    )
                    RuntimeSignpost.event("prefixCacheReuse", "prefix=\(prefixLength)")
                    return (cache, remaining, prefixLength)
                }
            }
        }
        return (try? model.newCache(parameters: parameters), tokens, 0)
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

#if !targetEnvironment(simulator)
/// Holds the live KV cache between turns. MLX arrays stay on the GPU device
/// that created them. Access is serialized by generation and unload.
private final class PrefixCacheBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storedCache: [KVCache]?
    private var storedTokens: [Int] = []

    var cache: [KVCache]? {
        lock.lock()
        defer { lock.unlock() }
        return storedCache
    }

    var tokens: [Int] {
        lock.lock()
        defer { lock.unlock() }
        return storedTokens
    }

    func store(cache: [KVCache], tokens: [Int]) {
        lock.lock()
        storedCache = cache
        storedTokens = tokens
        lock.unlock()
    }

    func clear() {
        lock.lock()
        storedCache = nil
        storedTokens = []
        lock.unlock()
    }
}

private struct GenerationRun: Sendable {
    var cachedPromptTokenCount: Int
    var timeToFirstToken: Duration?
    var tokensPerSecond: Double
    var tokenCount: Int
    var promptTime: TimeInterval
    var cancelled: Bool
}
#endif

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
