import Testing
@testable import Laoshi

struct LaoshiTests {
    @Test func mockLLMStreamsNonEmptyReply() async throws {
        let llm = MockLLMService()
        try await llm.load(model: .default)

        var tokens: [String] = []
        for try await token in llm.generate(prompt: "你好") {
            tokens.append(token)
        }

        #expect(!tokens.isEmpty)
        #expect(tokens.joined().contains("你好"))
    }

    @Test @MainActor func greetSetsCaption() {
        let tutor = TutorEngine(llm: MockLLMService())
        tutor.hanzi = ""
        tutor.pinyin = ""
        tutor.english = ""

        tutor.greet()

        #expect(tutor.level == .beginner)
        #expect(tutor.hanzi == "你好！")
        #expect(tutor.pinyin == "Nǐ hǎo!")
        #expect(tutor.english == "Hi!")
    }

    @Test @MainActor func ignoresSpeechDuringSideConversation() {
        let attention = MockAttentionService(state: .sideConversation)
        let tutor = TutorEngine(llm: MockLLMService(), attention: attention)
        let greeting = tutor.hanzi

        tutor.handleSpeech("今天天氣很好")

        #expect(tutor.hanzi == greeting)
    }
}
