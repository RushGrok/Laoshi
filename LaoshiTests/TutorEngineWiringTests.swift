import Foundation
import SwiftData
import Testing
@testable import Laoshi

struct TutorEngineWiringTests {
    @Test @MainActor func sendBuildsPromptAndFillsGeneratedCaption() async throws {
        let env = try makeEnv()
        env.tutor.send("你好")

        try await waitUntil(timeout: .seconds(4)) {
            !env.tutor.isGenerating
        }

        #expect(env.tutor.lastPrompt.contains("<|im_start|>system"))
        #expect(env.tutor.lastPrompt.contains("Level: beginner."))
        #expect(env.tutor.lastPrompt.contains("Learner: 你好"))
        #expect(env.tutor.lastPrompt.contains("<|im_start|>assistant"))

        let reply = try #require(env.tutor.messages.last)
        #expect(reply.speaker == .laoshi)
        #expect(reply.hanzi.contains("中文老师"))
        #expect(!reply.hanzi.contains("HANZI:"))
        #expect(reply.pinyin.localizedCaseInsensitiveContains("zhōngwén") || reply.pinyin.localizedCaseInsensitiveContains("lǎoshī") || !reply.pinyin.isEmpty)
        #expect(!reply.english.isEmpty)
        #expect(env.tutor.pinyin == reply.pinyin)
        #expect(env.tutor.english == reply.english)
    }

    @Test @MainActor func mistakeTurnLogsMistakeAndKnownWord() async throws {
        let env = try makeEnv()
        env.tutor.send("我是好")

        try await waitUntil(timeout: .seconds(4)) {
            !env.tutor.isGenerating
        }

        let reply = try #require(env.tutor.messages.last)
        #expect(reply.correction == "我很好")
        #expect(!reply.note.isEmpty)
        #expect(reply.hanzi.contains("请再说一次"))

        let mistakes = try env.context.fetch(FetchDescriptor<Mistake>())
        #expect(mistakes.count == 1)
        #expect(mistakes.first?.text == "我是好")
        #expect(mistakes.first?.correction == "我很好")

        let words = try env.context.fetch(FetchDescriptor<KnownWord>())
        #expect(words.contains { $0.hanzi == "我是好" })
        #expect(words.first { $0.hanzi == "我是好" }?.timesCorrect == 0)
    }

    @Test @MainActor func recentAccuracyCanRaiseLearnerLevel() async throws {
        let env = try makeEnv(
            adjuster: LevelAdjuster(
                windowSize: 2,
                minSamples: 2,
                promoteAccuracy: 0.85,
                demoteAccuracy: 0.40,
                cooldownTurns: 0
            )
        )

        env.tutor.send("你好")
        try await waitUntil(timeout: .seconds(4)) { !env.tutor.isGenerating }
        env.tutor.send("谢谢")
        try await waitUntil(timeout: .seconds(4)) { !env.tutor.isGenerating }

        #expect(env.tutor.level == .intermediate)
        #expect(env.defaults.string(forKey: "learnerLevel") == LearnerLevel.intermediate.rawValue)
    }

    @Test @MainActor func stopMidStreamLeavesASaneMessageWithoutTags() async throws {
        let env = try makeEnv(
            firstTokenDelay: .milliseconds(20),
            tokenDelay: .milliseconds(40)
        )

        env.tutor.send("你好")
        try await waitUntil(timeout: .seconds(2)) {
            env.tutor.liveHanzi.count >= 2
        }
        #expect(!env.tutor.liveHanzi.contains("HANZI:"))

        env.tutor.stopGeneration()
        try await waitUntil(timeout: .seconds(2)) {
            !env.tutor.isGenerating
        }

        let reply = try #require(env.tutor.messages.last)
        #expect(reply.speaker == .laoshi)
        #expect(!reply.hanzi.isEmpty)
        #expect(!reply.hanzi.contains("HANZI:"))
        #expect(!reply.hanzi.contains("ENGLISH:"))
        #expect(reply.hanzi == env.tutor.hanzi)

        let mistakes = try env.context.fetch(FetchDescriptor<Mistake>())
        #expect(mistakes.isEmpty)
    }

    @Test @MainActor func handleLearnerUtterancePublishesSpeakableTurn() async throws {
        let env = try makeEnv()
        await env.tutor.handleLearnerUtterance("你好")

        let result = try #require(env.tutor.lastTurnResult)
        #expect(!result.cancelled)
        #expect(result.learnerText == "你好")
        #expect(result.spokenHanzi.contains("中文老师"))
        #expect(!result.spokenHanzi.contains("HANZI:"))
        #expect(!result.spokenEnglish.isEmpty)
        #expect(!result.pinyin.isEmpty)
        #expect(result.message.hanzi == result.spokenHanzi)
    }

    @Test @MainActor func handleLearnerUtteranceHonorsAttentionGate() async throws {
        let env = try makeEnv(attention: MockAttentionService(state: .sideConversation))
        let count = env.tutor.messages.count

        let outcome = await env.tutor.handleLearnerUtterance("你好")

        #expect(outcome == .ignored)
        #expect(env.tutor.messages.count == count)
        #expect(env.tutor.lastTurnResult == nil)
        #expect(!env.tutor.isGenerating)
    }

    @Test @MainActor func speakableChunksArriveInOrderWithFinalTurn() async throws {
        let env = try makeEnv()
        let collector = ChunkCollector()
        let stream = env.tutor.speakableChunks()
        let listen = Task {
            for await chunk in stream {
                await collector.append(chunk)
            }
        }
        await Task.yield()

        let outcome = await env.tutor.handleLearnerUtterance("你好")
        try await waitUntil(timeout: .seconds(2)) {
            await collector.count >= 3
        }
        listen.cancel()

        let chunks = await collector.chunks
        #expect(chunks.map(\.index) == Array(0..<chunks.count))
        #expect(chunks.map(\.hanzi) == [
            "你好！",
            "我是你的中文老师。",
            "今天我们慢慢说，好吗？"
        ])
        #expect(chunks[0].english.contains("Hi"))
        #expect(chunks.allSatisfy { !$0.hanzi.contains("HANZI:") })

        guard case .completed(let result) = outcome else {
            Issue.record("Expected a completed turn")
            return
        }
        #expect(result.spokenHanzi.contains("中文老师"))
        #expect(!result.pinyin.isEmpty)
        #expect(!result.spokenEnglish.isEmpty)
        #expect(env.tutor.lastTurnResult == result)
    }

    @Test @MainActor func cancelMidStreamEndsChunkFlowWithCancelledResult() async throws {
        let env = try makeEnv(
            firstTokenDelay: .milliseconds(20),
            tokenDelay: .milliseconds(30)
        )
        let collector = ChunkCollector()
        let stream = env.tutor.speakableChunks()
        let listen = Task {
            for await chunk in stream {
                await collector.append(chunk)
            }
        }

        let turn = Task { await env.tutor.handleLearnerUtterance("你好") }
        try await waitUntil(timeout: .seconds(2)) {
            env.tutor.liveHanzi.count >= 2
        }
        env.tutor.stopGeneration()
        env.tutor.stopGeneration()
        let outcome = await turn.value
        listen.cancel()

        switch outcome {
        case .cancelled(let result):
            #expect(result?.cancelled == true)
            #expect(!(result?.spokenHanzi.contains("HANZI:") ?? true))
        default:
            Issue.record("Expected a cancelled turn")
        }
        let chunks = await collector.chunks
        #expect(chunks.allSatisfy { !$0.hanzi.contains("HANZI:") && !$0.hanzi.contains("ENGLISH:") })
        #expect(!env.tutor.isGenerating)
    }

    @Test @MainActor func stopGenerationIsIdempotent() async throws {
        let env = try makeEnv(
            firstTokenDelay: .milliseconds(20),
            tokenDelay: .milliseconds(40)
        )

        env.tutor.send("你好")
        try await waitUntil(timeout: .seconds(2)) {
            env.tutor.liveHanzi.count >= 2
        }

        env.tutor.stopGeneration()
        env.tutor.stopGeneration()
        try await waitUntil(timeout: .seconds(2)) {
            !env.tutor.isGenerating
        }
        env.tutor.stopGeneration()

        #expect(!env.tutor.isGenerating)
        #expect(env.tutor.lastTurnResult?.cancelled == true)
        #expect(!(env.tutor.messages.last?.hanzi.contains("HANZI:") ?? true))
    }

    @Test @MainActor func liveStreamHidesTagPrefixes() {
        #expect(TutorEngine.streamingHanzi(from: "HAN") == "")
        #expect(TutorEngine.streamingHanzi(from: "HANZI: 你好") == "你好")
        #expect(!TutorEngine.streamingHanzi(from: "HANZI: 你好！\nENGLISH: Hi!").contains("HANZI:"))
    }

    private struct Env {
        let tutor: TutorEngine
        let context: ModelContext
        let defaults: UserDefaults
    }

    @MainActor
    private func makeEnv(
        firstTokenDelay: Duration = .milliseconds(5),
        tokenDelay: Duration = .milliseconds(1),
        adjuster: LevelAdjuster = LevelAdjuster(),
        attention: MockAttentionService = MockAttentionService()
    ) throws -> Env {
        let container = try ModelContainer(
            for: KnownWord.self, Mistake.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = ModelContext(container)
        let suite = "laoshi.wiring.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)

        let llm = MockLLMService(
            firstTokenDelay: firstTokenDelay,
            tokenDelay: tokenDelay
        )
        let tutor = TutorEngine(
            llm: llm,
            attention: attention,
            uiFlushInterval: .milliseconds(8),
            modelContext: context,
            levelAdjuster: adjuster,
            defaults: defaults,
            restorePersistedLevel: false
        )
        return Env(tutor: tutor, context: context, defaults: defaults)
    }
}

private actor ChunkCollector {
    private(set) var chunks: [SpeakableChunk] = []

    var count: Int { chunks.count }

    func append(_ chunk: SpeakableChunk) {
        chunks.append(chunk)
    }
}

@MainActor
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
    throw WiringTimeoutError()
}

private struct WiringTimeoutError: Error {}
