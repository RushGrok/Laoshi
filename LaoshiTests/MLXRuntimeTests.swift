import Foundation
import Synchronization
import Testing
@testable import Laoshi

struct MLXRuntimeTests {
    @Test func huggingFaceRepoIDsMatchThePinnedQwenModels() {
        #expect(ModelChoice.qwen0_5B.huggingFaceRepoID == "mlx-community/Qwen2.5-0.5B-Instruct-4bit")
        #expect(ModelChoice.qwen1_5B.huggingFaceRepoID == "mlx-community/Qwen2.5-1.5B-Instruct-4bit")
        #expect(ModelChoice.qwen1_5B.storageFolderName == "Qwen2.5-1.5B-Instruct-4bit")
        #expect(ModelChoice.qwen0_5B.huggingFaceRevision == "a5339a4131f135d0fdc6a5c8b5bbed2753bbe0f3")
        #expect(ModelChoice.qwen1_5B.huggingFaceRevision == "8b403126fc14f14cfc99bb4cfa72ecbc129ea677")
    }

    @Test func tutoringSamplingDefaultsAreConservative() {
        let sampling = SamplingConfiguration.tutoring
        #expect(sampling.temperature >= 0.6 && sampling.temperature <= 0.7)
        #expect(sampling.topP == 0.9)
        #expect(sampling.maxTokens == ThermalPowerPolicy.nominalMaxTokens)
        #expect(sampling.maxTokens <= 192)
        #expect(sampling.repetitionPenalty >= 1)
        #expect(sampling.clamped().temperature == sampling.temperature)
    }

    @Test func samplingClampsOutOfRangeValues() {
        let clamped = SamplingConfiguration(
            temperature: 9,
            topP: 1.4,
            maxTokens: 0,
            repetitionPenalty: 0.2,
            repetitionContextSize: -4
        ).clamped()
        #expect(clamped.temperature == 2)
        #expect(clamped.topP == 1)
        #expect(clamped.maxTokens == 1)
        #expect(clamped.repetitionPenalty == 1)
        #expect(clamped.repetitionContextSize == 0)
    }

    @Test func stopTokenHandlingRecognizesImEndAndEOS() {
        let eos = StopTokenHandling.eosTokenIDs(tokenizerEOS: 151_645) { token in
            token == "<|im_end|>" ? 151_645 : (token == "<|endoftext|>" ? 151_643 : nil)
        }
        #expect(eos.contains(151_645))
        #expect(eos.contains(151_643))
        #expect(
            StopTokenHandling.shouldStop(
                decodedToken: "<|im_end|>",
                tokenID: nil,
                eosTokenIDs: eos
            )
        )
        #expect(
            StopTokenHandling.shouldStop(
                decodedToken: "你好",
                tokenID: 151_643,
                eosTokenIDs: eos
            )
        )
        #expect(
            !StopTokenHandling.shouldStop(
                decodedToken: "你好",
                tokenID: 42,
                eosTokenIDs: eos
            )
        )
        #expect(StopTokenHandling.strippingStopTokens(from: "你好<|im_end|>") == "你好")
    }

    @Test func fallbackUses0_5BWhenMemoryIsLow() {
        let decision = ModelFallback.decide(
            requested: .qwen1_5B,
            availableMemoryBytes: 800_000_000,
            ready0_5B: true,
            ready1_5B: true
        )
        #expect(decision.choice == .qwen0_5B)
        #expect(decision.reason == .lowMemory)
    }

    @Test func fallbackUses0_5BWhen1_5BIsNotReady() {
        let decision = ModelFallback.decide(
            requested: .qwen1_5B,
            availableMemoryBytes: 3_000_000_000,
            ready0_5B: true,
            ready1_5B: false
        )
        #expect(decision.choice == .qwen0_5B)
        #expect(decision.reason == .preferredNotReady)
    }

    @Test func fallbackUses0_5BAfter1_5BLoadFailure() {
        let decision = ModelFallback.decide(
            requested: .qwen1_5B,
            availableMemoryBytes: 3_000_000_000,
            ready0_5B: true,
            ready1_5B: true,
            loadFailed: .qwen1_5B
        )
        #expect(decision.choice == .qwen0_5B)
        #expect(decision.reason == .loadFailed)
    }

    @Test func fallbackKeeps1_5BWhenReadyAndMemoryAllows() {
        let decision = ModelFallback.decide(
            requested: .qwen1_5B,
            availableMemoryBytes: 3_000_000_000,
            ready0_5B: true,
            ready1_5B: true
        )
        #expect(decision.choice == .qwen1_5B)
        #expect(decision.reason == .requested)
    }

    @Test func fallbackHonorsAnExplicit0_5BRequest() {
        let decision = ModelFallback.decide(
            requested: .qwen0_5B,
            availableMemoryBytes: 3_000_000_000,
            ready0_5B: true,
            ready1_5B: true
        )
        #expect(decision.choice == .qwen0_5B)
        #expect(decision.reason == .requested)
    }

    @Test func downloadedLocatorReportsReadyOnlyAfterAVerifiedManifest() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("LaoshiLocator-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let storage = ModelStorage(rootDirectory: root)
        try storage.prepareRoot()
        let locator = DownloadedModelLocator(storage: storage)
        #expect(await locator.isReady(.qwen0_5B) == false)
        await #expect(throws: ModelLocatorError.self) {
            _ = try await locator.localModelDirectory(for: .qwen0_5B)
        }

        try storage.prepareModelDirectory(for: .qwen0_5B)
        let config = Data("{\"model\":\"qwen\"}".utf8)
        let weights = Data("weights".utf8)
        try config.write(to: storage.fileURL(for: .qwen0_5B, path: "config.json"))
        try weights.write(to: storage.fileURL(for: .qwen0_5B, path: "model.safetensors"))
        #expect(await locator.isReady(.qwen0_5B) == false)

        try storage.writeManifest(
            ModelInstallManifest(
                repoID: ModelChoice.qwen0_5B.huggingFaceRepoID,
                revision: ModelChoice.qwen0_5B.huggingFaceRevision,
                files: [
                    ModelRemoteFile(path: "config.json", size: Int64(config.count), sha256: nil, gitSHA1: nil),
                    ModelRemoteFile(path: "model.safetensors", size: Int64(weights.count), sha256: nil, gitSHA1: nil)
                ],
                verifiedAt: Date()
            ),
            for: .qwen0_5B
        )
        #expect(await locator.isReady(.qwen0_5B) == true)
        let resolved = try await locator.localModelDirectory(for: .qwen0_5B)
        #expect(resolved.standardizedFileURL == storage.directory(for: .qwen0_5B).standardizedFileURL)
        #expect(await locator.isReady(.qwen1_5B) == false)
    }

    @Test func downloadedLocatorUsesLaoshiModelsFolderNames() throws {
        let storage = try ModelStorage.applicationSupport()
        #expect(storage.rootDirectory.lastPathComponent == "LaoshiModels")
        #expect(storage.directory(for: .qwen1_5B).lastPathComponent == "Qwen2.5-1.5B-Instruct-4bit")
    }

    @Test func simulatorAndTestsAlwaysResolveToMock() {
        let kind = LLMRuntimeAvailability.resolvedKind(
            defaults: UserDefaults(suiteName: "laoshi.runtime.tests") ?? .standard,
            arguments: ["-useMLXLLM"],
            isSimulator: true,
            isRunningTests: true
        )
        #expect(kind == .mock)
    }

    @Test @MainActor func reloadBeforeGenerateRecoversAfterUnload() async throws {
        let llm = LoadRequiredMockLLM()
        try await llm.load(model: .default)
        let tutor = TutorEngine(
            llm: llm,
            uiFlushInterval: .milliseconds(10),
            restorePersistedLevel: false
        )
        tutor.ensureModelLoaded = {
            try? await llm.load(model: tutor.model)
        }

        await llm.unload()
        #expect(llm.isLoaded == false)

        tutor.send("你好")
        try await waitUntil(timeout: .seconds(3)) {
            !tutor.isGenerating && (tutor.messages.last?.speaker == .laoshi)
        }

        #expect(llm.isLoaded)
        #expect(tutor.messages.last?.hanzi.contains("你好") == true)
    }

    @Test func finishedStreamDoesNotCancelTheNextGeneration() async throws {
        let slot = GenerationSlot()
        let first = slot.start()
        slot.finish(first, termination: .finished(nil))
        let second = slot.start()
        // A late finish from the previous reply must leave the new task alone.
        slot.finish(first, termination: .finished(nil))
        try await Task.sleep(for: .milliseconds(30))
        #expect(!second.isCancelled)

        slot.finish(second, termination: .cancelled)
        #expect(second.isCancelled)
        #expect(GenerationStreamTermination.shouldCancelOwnTask(.finished(nil)) == false)
        #expect(GenerationStreamTermination.shouldCancelOwnTask(.cancelled))
    }

    @Test func mlxRuntimeErrorIsEquatableAndDescribesTheFailure() {
        let error = MLXLLMServiceError.runtime("asyncEval failed")
        #expect(error == .runtime("asyncEval failed"))
        #expect(error.errorDescription == "asyncEval failed")
        MLXErrorSafety.install()
        MLXErrorSafety.record("metal command buffer failed")
        #expect(MLXErrorSafety.peekError() == "metal command buffer failed")
        #expect(MLXErrorSafety.takeError() == "metal command buffer failed")
        #expect(MLXErrorSafety.takeError() == nil)
    }

    @Test @MainActor func thrownGenerationErrorCancelsTheReplyAndKeepsTheEngineUsable() async throws {
        let llm = ThrowingLLM()
        let tutor = TutorEngine(
            llm: llm,
            uiFlushInterval: .milliseconds(10),
            restorePersistedLevel: false
        )
        tutor.send("你好")
        try await waitUntil(timeout: .seconds(2)) {
            !tutor.isGenerating
        }
        #expect(!tutor.isGenerating)
        #expect(tutor.messages.contains { $0.speaker == .learner && $0.hanzi == "你好" })

        llm.shouldThrow = false
        tutor.send("谢谢")
        try await waitUntil(timeout: .seconds(3)) {
            !tutor.isGenerating && tutor.messages.last?.speaker == .laoshi
        }
        #expect(!tutor.isGenerating)
        #expect(tutor.messages.last?.speaker == .laoshi)
        #expect(!(tutor.messages.last?.hanzi.isEmpty ?? true))
    }

    @Test func deviceLaunchArgumentCanForceMock() {
        let defaults = UserDefaults(suiteName: "laoshi.runtime.mock") ?? .standard
        defaults.set(true, forKey: LLMRuntimeAvailability.useMLXDefaultsKey)
        let kind = LLMRuntimeAvailability.resolvedKind(
            defaults: defaults,
            arguments: ["-useMockLLM"],
            isSimulator: false,
            isRunningTests: false
        )
        #expect(kind == .mock)
    }
}

/// Throws once so a runtime failure can be handled without trapping.
private final class ThrowingLLM: LLMService, Sendable {
    private let state = Mutex(true)

    var shouldThrow: Bool {
        get { state.withLock { $0 } }
        set { state.withLock { $0 = newValue } }
    }

    func load(model: ModelChoice) async throws {
        _ = model
    }

    func unload() async {}

    nonisolated func generate(prompt: String) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            if self.shouldThrow {
                continuation.finish(throwing: MLXLLMServiceError.runtime("asyncEval failed"))
                return
            }
            for token in MockLLMService.tokenize(MockLLMService.cannedReply(for: prompt)) {
                continuation.yield(token)
            }
            continuation.finish()
        }
    }

    nonisolated func cancel() {}
}

/// Mock that refuses to generate until `load` runs again.
private final class LoadRequiredMockLLM: LLMService, Sendable {
    private let loaded = Mutex(false)

    var isLoaded: Bool {
        loaded.withLock { $0 }
    }

    func load(model: ModelChoice) async throws {
        _ = model
        loaded.withLock { $0 = true }
    }

    func unload() async {
        loaded.withLock { $0 = false }
    }

    nonisolated func generate(prompt: String) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                guard self.isLoaded else {
                    continuation.finish(throwing: MLXLLMServiceError.modelNotLoaded)
                    return
                }
                for token in MockLLMService.tokenize(MockLLMService.structuredReply(for: prompt)) {
                    continuation.yield(token)
                }
                continuation.finish()
            }
            continuation.onTermination = { termination in
                if GenerationStreamTermination.shouldCancelOwnTask(termination) {
                    task.cancel()
                }
            }
        }
    }

    nonisolated func cancel() {}
}

/// Records whether a late stream termination cancels a newer generation task.
private final class GenerationSlot: @unchecked Sendable {
    private var current: Task<Void, Never>?

    func start() -> Task<Void, Never> {
        let task = Task<Void, Never> {
            try? await Task.sleep(for: .seconds(5))
        }
        current = task
        return task
    }

    func finish(
        _ task: Task<Void, Never>,
        termination: AsyncThrowingStream<String, Error>.Continuation.Termination
    ) {
        if GenerationStreamTermination.shouldCancelOwnTask(termination) {
            task.cancel()
        }
    }
}

private func waitUntil(
    timeout: Duration,
    poll: Duration = .milliseconds(15),
    condition: @escaping @MainActor () async -> Bool
) async throws {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
        if await condition() {
            return
        }
        try await Task.sleep(for: poll)
    }
    Issue.record("Timed out waiting for condition")
    throw TimeoutError()
}

private struct TimeoutError: Error {}
