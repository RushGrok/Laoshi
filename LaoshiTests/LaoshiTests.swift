import Foundation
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

    @Test func defaultModelIsQwen1_5BAndAllChoicesAre4Bit() {
        #expect(ModelChoice.default == .qwen1_5B)
        #expect(ModelChoice.qwen0_5B.huggingFaceID == "mlx-community/Qwen2.5-0.5B-Instruct-4bit")
        #expect(ModelChoice.qwen1_5B.huggingFaceID == "mlx-community/Qwen2.5-1.5B-Instruct-4bit")
        #expect(ModelChoice.qwen3B.huggingFaceID == "mlx-community/Qwen2.5-3B-Instruct-4bit")
        #expect(ModelChoice.allCases.count == 3)
    }

    @Test func tutorPromptRaisesTheMaxTokenCap() {
        let request = GenerationRequest.tutor(userPrompt: "你好")
        #expect(request.systemPrompt.contains("Teacher Colton"))
        #expect(request.maxTokens >= 512)
        #expect(GenerationRequest.runtimeTest.maxTokens >= 512)
        #expect(GenerationRequest.defaultMaxTokens >= 512)
    }

    @Test func simulatorRuntimeRefusesToLoadTheModel() async {
        #if targetEnvironment(simulator)
        #expect(!LLMRuntimeAvailability.isSupported)
        let runtime = SimulatorModelRuntime()
        do {
            _ = try await runtime.load(model: .runtimeTest, from: URL(fileURLWithPath: "/tmp")) { _ in }
            Issue.record("Simulator runtime should refuse to load MLX weights")
        } catch let error as ModelRuntimeError {
            #expect(error == .simulatorUnsupported)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
        #else
        #expect(LLMRuntimeAvailability.isSupported)
        #endif
    }

    @Test func speechSplitterSeparatesChineseAndEnglish() {
        let segments = SpeechTextSplitter.segments(in: "你好！ Nǐ hǎo! Hello!")
        #expect(segments.contains(where: { $0.kind == .chinese && $0.text.contains("你好") }))
        #expect(segments.contains(where: { $0.kind == .english && $0.text.localizedCaseInsensitiveContains("hello") }))
    }

    @Test func replyParserReadsHanziPinyinAndEnglish() {
        let parsed = TutorReplyParser.parse(
            """
            你好！我是Colton老师。
            Nǐ hǎo! Wǒ shì Colton lǎoshī.
            English: Hello! I am Teacher Colton.
            """
        )
        #expect(parsed.hanzi.contains("你好"))
        #expect(parsed.pinyin.contains("Nǐ hǎo"))
        #expect(parsed.english.localizedCaseInsensitiveContains("Teacher Colton"))
    }
}
