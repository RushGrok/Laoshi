import Testing
@testable import Laoshi

struct TutorBrainStubTests {
    @Test func attentionGateRespondsOnlyWhenAddressing() {
        #expect(AttentionGate.shouldRespond(state: .addressing))
        #expect(!AttentionGate.shouldRespond(state: .sideConversation))
        #expect(!AttentionGate.shouldRespond(state: .away))

        let addressing = MockAttentionService(state: .addressing)
        let side = MockAttentionService(state: .sideConversation)
        #expect(AttentionGate.shouldRespond(using: addressing))
        #expect(!AttentionGate.shouldRespond(using: side))
    }

    @Test func toneErrorTrackerStubRecordsNothingYet() {
        let tracker = StubToneErrorTracker()
        tracker.record(ToneErrorEvent(hanzi: "妈", expectedTone: 1, heardTone: 3))
        #expect(tracker.recentErrors().isEmpty)
    }

    @Test func mockGenerateStreamsTheStructuredTutorReply() async throws {
        let llm = MockLLMService()
        try await llm.load(model: .default)

        var tokens: [String] = []
        for try await token in llm.generate(prompt: "你好") {
            tokens.append(token)
        }

        #expect(tokens.joined().contains("你好"))
        #expect(tokens.joined().contains("HANZI:"))
        #expect(tokens.joined().contains("ENGLISH:"))
    }
}
