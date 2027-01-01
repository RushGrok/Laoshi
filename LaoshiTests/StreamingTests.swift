import Foundation
import Testing
@testable import Laoshi

struct StreamingTests {
    @Test func mockStreamHonorsTaskCancellation() async throws {
        let llm = MockLLMService(
            firstTokenDelay: .milliseconds(20),
            tokenDelay: .milliseconds(40)
        )
        try await llm.load(model: .default)

        let collector = TokenCollector()
        let task = Task {
            do {
                for try await token in llm.generate(prompt: "你好") {
                    await collector.append(token)
                    try Task.checkCancellation()
                }
            } catch is CancellationError {
                // Expected when the consumer Task is cancelled mid-stream.
            }
        }

        try await waitUntil(timeout: .seconds(2)) {
            await collector.count >= 2
        }
        task.cancel()
        llm.cancel()
        _ = await task.result

        let partial = await collector.tokens
        #expect(!partial.isEmpty)
        #expect(partial.joined().count < MockLLMService.structuredReply(for: "你好").count)

        try await Task.sleep(for: .milliseconds(200))
        let after = await collector.tokens
        #expect(after == partial)
    }

    @Test @MainActor func tutorStreamsTokensIntoLiveBubble() async throws {
        let llm = MockLLMService(
            firstTokenDelay: .milliseconds(15),
            tokenDelay: .milliseconds(8)
        )
        try await llm.load(model: .default)
        let tutor = TutorEngine(
            llm: llm,
            uiFlushInterval: .milliseconds(10),
            restorePersistedLevel: false
        )

        tutor.send("你好")
        #expect(tutor.isGenerating)
        #expect(tutor.messages.last?.speaker == .learner)

        try await waitUntil(timeout: .seconds(2)) {
            tutor.liveHanzi.count >= 2
        }
        #expect(tutor.isGenerating)
        #expect(!tutor.liveHanzi.isEmpty)

        try await waitUntil(timeout: .seconds(4)) {
            !tutor.isGenerating
        }

        let reply = try #require(tutor.messages.last)
        #expect(reply.speaker == .laoshi)
        #expect(reply.hanzi.contains("中文老师"))
        #expect(!reply.pinyin.isEmpty)
        #expect(!reply.english.isEmpty)
        #expect(tutor.liveHanzi.isEmpty)
        #expect(tutor.metrics.tokenCount > 1)
        #expect(tutor.metrics.timeToFirstToken != nil)
        #expect(tutor.metrics.tokensPerSecond > 0)
    }

    @Test @MainActor func stopCancelsGenerationAndKeepsPartialText() async throws {
        let llm = MockLLMService(
            firstTokenDelay: .milliseconds(20),
            tokenDelay: .milliseconds(50)
        )
        try await llm.load(model: .default)
        let tutor = TutorEngine(
            llm: llm,
            uiFlushInterval: .milliseconds(10),
            restorePersistedLevel: false
        )

        tutor.send("你好")
        try await waitUntil(timeout: .seconds(2)) {
            tutor.liveHanzi.count >= 2
        }

        let partial = tutor.liveHanzi
        tutor.stopGeneration()

        try await waitUntil(timeout: .seconds(2)) {
            !tutor.isGenerating
        }

        #expect(!tutor.isGenerating)
        let reply = try #require(tutor.messages.last)
        #expect(reply.speaker == .laoshi)
        #expect(reply.hanzi.hasPrefix(String(partial.prefix(2))))
        #expect(!reply.hanzi.contains("HANZI:"))
        #expect(reply.hanzi.count < MockLLMService.structuredTutorReply(for: "你好").hanzi.count)
        #expect(reply.hanzi == tutor.hanzi)

        let frozen = reply.hanzi
        try await Task.sleep(for: .milliseconds(250))
        #expect(tutor.messages.last?.hanzi == frozen)
        #expect(!tutor.isGenerating)
    }

    @Test @MainActor func sendAfterStopStreamsASecondReply() async throws {
        let llm = MockLLMService(
            firstTokenDelay: .milliseconds(20),
            tokenDelay: .milliseconds(40)
        )
        try await llm.load(model: .default)
        let tutor = TutorEngine(
            llm: llm,
            uiFlushInterval: .milliseconds(10),
            restorePersistedLevel: false
        )

        tutor.send("你好")
        try await waitUntil(timeout: .seconds(2)) {
            tutor.liveHanzi.count >= 2
        }
        tutor.stopGeneration()
        try await waitUntil(timeout: .seconds(2)) {
            !tutor.isGenerating
        }

        tutor.send("谢谢")
        #expect(tutor.isGenerating)

        try await waitUntil(timeout: .seconds(2)) {
            tutor.liveHanzi.count >= 2 || (!tutor.isGenerating && (tutor.messages.last?.hanzi.count ?? 0) >= 2)
        }

        try await waitUntil(timeout: .seconds(4)) {
            !tutor.isGenerating
        }

        let reply = try #require(tutor.messages.last)
        #expect(reply.speaker == .laoshi)
        #expect(!reply.hanzi.isEmpty)
        #expect(reply.hanzi.contains("请再说一次") || reply.hanzi.contains("很好"))
    }

    @Test func timeToFirstTokenUsesStartAndFirstOffsets() {
        let ttft = GenerationMetricsMath.timeToFirstToken(
            start: .milliseconds(0),
            firstToken: .milliseconds(180)
        )
        #expect(ttft == .milliseconds(180))
        #expect(abs(ttft.milliseconds - 180) < 0.001)
    }

    @Test func tokensPerSecondUsesDecodeWindowAfterFirstToken() {
        let tps = GenerationMetricsMath.tokensPerSecond(
            tokenCount: 11,
            firstToken: .milliseconds(200),
            lastToken: .milliseconds(700)
        )
        // 10 decode steps over 500 ms = 20 tok/s
        #expect(abs(tps - 20) < 0.001)

        let single = GenerationMetricsMath.tokensPerSecond(
            tokenCount: 1,
            firstToken: .milliseconds(200),
            lastToken: .milliseconds(200)
        )
        #expect(single == 0)
    }

    @Test func generationMeterRecordsTTFTAndTPS() {
        var meter = GenerationMeter()
        meter.start(at: .zero)
        meter.recordToken(at: .milliseconds(120))
        meter.recordToken(at: .milliseconds(170))
        meter.recordToken(at: .milliseconds(220))

        #expect(meter.tokenCount == 3)
        #expect(meter.timeToFirstToken == .milliseconds(120))
        #expect(abs(meter.tokensPerSecond - 20) < 0.001)
    }

    @Test @MainActor func taggedReplyMapsOntoBubbleFields() {
        let raw = """
        HANZI: 你好！我是你的中文老师。
        ENGLISH: Hi! I'm your Chinese teacher.
        """
        #expect(TutorEngine.streamingHanzi(from: raw) == "你好！我是你的中文老师。")
        let caption = TutorEngine.caption(from: raw, level: .beginner)
        #expect(caption.hanzi == "你好！我是你的中文老师。")
        #expect(!caption.pinyin.isEmpty)
        #expect(caption.english.contains("Chinese teacher"))
        #expect(!caption.hanzi.contains("HANZI:"))
    }

    @Test func tokenBatcherHoldsChunksUntilFlush() {
        var batcher = TokenBatcher()
        batcher.append("你")
        batcher.append("好")
        #expect(batcher.hasPending)
        #expect(batcher.flush() == "你好")
        #expect(!batcher.hasPending)
        #expect(batcher.flush().isEmpty)
    }
}

private actor TokenCollector {
    private(set) var tokens: [String] = []

    var count: Int { tokens.count }

    func append(_ token: String) {
        tokens.append(token)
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
