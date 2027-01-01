import SwiftData
import Testing
@testable import Laoshi

struct LaoshiTests {
    @Test func mockLLMStreamsNonEmptyReply() async throws {
        let llm = MockLLMService(
            firstTokenDelay: .milliseconds(5),
            tokenDelay: .milliseconds(1)
        )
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
        let llm = MockLLMService(
            firstTokenDelay: .milliseconds(5),
            tokenDelay: .milliseconds(1)
        )
        try await llm.load(model: .default)
        llm.cancel()

        var tokens: [String] = []
        for try await token in llm.generate(prompt: "你好") {
            tokens.append(token)
        }

        #expect(!tokens.isEmpty)
        #expect(tokens.joined().contains("你好"))
    }

    @Test func cannedReplyMatchesHiAsAWholeWord() {
        let greeting = "你好！我是你的中文老师。今天我们慢慢说，好吗？"
        #expect(MockLLMService.cannedReply(for: "hi") == greeting)
        #expect(MockLLMService.cannedReply(for: "Hi!") == greeting)
        #expect(MockLLMService.cannedReply(for: "this") != greeting)
        #expect(MockLLMService.cannedReply(for: "Chinese") != greeting)
        #expect(MockLLMService.cannedReply(for: "this is Chinese") != greeting)
    }

    @Test @MainActor func greetSetsCaption() {
        let tutor = TutorEngine(llm: MockLLMService(), restorePersistedLevel: false)
        tutor.hanzi = ""
        tutor.pinyin = ""
        tutor.english = ""

        tutor.greet()

        #expect(tutor.level == .beginner)
        #expect(tutor.hanzi == "你好！")
        #expect(tutor.pinyin == "Nǐ hǎo!")
        #expect(tutor.english == "Hi!")
        #expect(tutor.messages.count == 1)
        #expect(tutor.messages[0].speaker == .laoshi)
        #expect(tutor.messages[0].pinyin == "Nǐ hǎo!")
        #expect(tutor.messages[0].english == "Hi!")
    }

    @Test @MainActor func ignoresSpeechDuringSideConversation() async throws {
        let attention = MockAttentionService(state: .sideConversation)
        let tutor = TutorEngine(
            llm: MockLLMService(),
            attention: attention,
            restorePersistedLevel: false
        )
        let greeting = tutor.hanzi
        let count = tutor.messages.count

        tutor.handleSpeech("今天天氣很好")
        try await Task.sleep(for: .milliseconds(30))

        #expect(tutor.hanzi == greeting)
        #expect(tutor.messages.count == count)
        #expect(!tutor.isGenerating)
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
