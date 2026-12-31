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

    @Test func runtimeTestUsesTinyQwenModel() {
        #expect(ModelChoice.runtimeTest == .qwen0_5B)
        #expect(ModelChoice.runtimeTest.huggingFaceID == "mlx-community/Qwen2.5-0.5B-Instruct-4bit")
        #expect(ModelChoice.qwen1_5B.huggingFaceID == "mlx-community/Qwen2.5-1.5B-Instruct-4bit")
    }

    @Test func runtimeTestPromptAsksTeacherColtonToIntroduceHimself() {
        let request = GenerationRequest.runtimeTest
        #expect(request.systemPrompt.contains("Teacher Colton"))
        #expect(request.userPrompt.localizedCaseInsensitiveContains("introduce yourself"))
        #expect(request.userPrompt.localizedCaseInsensitiveContains("pinyin"))
        #expect(request.maxTokens > 0)
    }

    @Test func simulatorRuntimeRefusesToLoadTheModel() async {
        #if targetEnvironment(simulator)
        #expect(!LLMRuntimeAvailability.isSupported)
        let runtime = SimulatorModelRuntime()
        do {
            _ = try await runtime.load(model: .runtimeTest) { _ in }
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
}
