import SwiftData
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
        #expect(tokens.count > 1)
    }

    @Test func mockLLMStreamsAgainAfterCancel() async throws {
        let llm = MockLLMService()
        try await llm.load(model: .default)
        llm.cancel()

        var tokens: [String] = []
        for try await token in llm.generate(prompt: "你好") {
            tokens.append(token)
        }

        #expect(!tokens.isEmpty)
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

    @Test func knownWordHanziStaysUnique() throws {
        let container = try ModelContainer(
            for: KnownWord.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = ModelContext(container)

        context.insert(KnownWord(hanzi: "你好", pinyin: "nǐ hǎo", english: "hello"))
        try context.save()
        context.insert(KnownWord(hanzi: "你好", pinyin: "ní hǎo", english: "hi"))
        try? context.save()

        let words = try context.fetch(FetchDescriptor<KnownWord>())
        #expect(words.count == 1)
        #expect(words.first?.hanzi == "你好")
    }
}
