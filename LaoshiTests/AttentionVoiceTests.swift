import Testing
@testable import Laoshi

struct AttentionVoiceTests {
    @Test func wakePhraseAlwaysAddressesTheTutor() {
        let side = MockAttentionService(state: .sideConversation)
        #expect(AttentionGate.shouldRespond(utterance: "Laoshi 你好", using: side))
        #expect(AttentionGate.shouldRespond(utterance: "老师，怎么说 hello", using: side))
        #expect(AttentionGate.shouldRespond(utterance: "老師我想喝茶", using: side))
        #expect(!AttentionGate.shouldRespond(utterance: "今天天气很好", using: side))
        #expect(!WakePhrase.matches("classroom"))
        #expect(WakePhrase.matches("laoshi"))
    }

    @Test @MainActor func handleLearnerUtteranceIgnoresSideConversation() async throws {
        let attention = MockAttentionService(state: .sideConversation)
        let tutor = TutorEngine(
            llm: MockLLMService(firstTokenDelay: .milliseconds(5), tokenDelay: .milliseconds(1)),
            attention: attention,
            restorePersistedLevel: false
        )
        let count = tutor.messages.count

        let outcome = await tutor.handleLearnerUtterance("今天天气很好")

        #expect(outcome == .ignored)
        #expect(tutor.messages.count == count)
        #expect(!tutor.isGenerating)
    }

    @Test @MainActor func wakeWordOverridesAttentionGateInsideTheEngine() async throws {
        let attention = MockAttentionService(state: .sideConversation)
        let tutor = TutorEngine(
            llm: MockLLMService(firstTokenDelay: .milliseconds(5), tokenDelay: .milliseconds(1)),
            attention: attention,
            uiFlushInterval: .milliseconds(8),
            restorePersistedLevel: false
        )

        let outcome = await tutor.handleLearnerUtterance("Laoshi 你好")

        guard case .completed(let result) = outcome else {
            Issue.record("Expected the wake word to reach the tutor")
            return
        }
        #expect(result.spokenHanzi.contains("中文老师") || result.spokenHanzi.contains("你好"))
        #expect(tutor.messages.contains { $0.speaker == .learner && $0.hanzi.contains("Laoshi") })
    }

    @Test @MainActor func conversationSessionDoesNotDoubleGateAndHonorsIgnoredTurns() async throws {
        let attention = MockAttentionService(state: .sideConversation)
        let tutor = TutorEngine(
            llm: MockLLMService(firstTokenDelay: .milliseconds(5), tokenDelay: .milliseconds(1)),
            attention: attention,
            restorePersistedLevel: false
        )
        let player = MockSpeechPlayer()
        let session = VoiceConversationSession(
            tutor: tutor,
            player: player,
            speakGreetingOnStart: false,
            usesLiveAudio: false
        )
        await session.start()
        let count = tutor.messages.count

        await session.handleRecognizedUtterance("我们去吃饭吧")

        #expect(tutor.messages.count == count)
        #expect(player.spokenSegments.isEmpty)
        #expect(!tutor.isGenerating)
    }

    @Test @MainActor func conversationSessionSendsWakeWordDuringSideConversation() async throws {
        let attention = MockAttentionService(state: .sideConversation)
        let tutor = TutorEngine(
            llm: MockLLMService(firstTokenDelay: .milliseconds(5), tokenDelay: .milliseconds(1)),
            attention: attention,
            uiFlushInterval: .milliseconds(8),
            restorePersistedLevel: false
        )
        let player = MockSpeechPlayer()
        let session = VoiceConversationSession(
            tutor: tutor,
            player: player,
            speakGreetingOnStart: false,
            usesLiveAudio: false
        )
        await session.start()

        await session.handleRecognizedUtterance("老师 你好")

        #expect(tutor.messages.contains { $0.speaker == .learner })
        #expect(!player.spokenSegments.isEmpty)
        #expect(player.spokenSegments.contains { $0.language == .chinese })
        #expect(player.spokenSegments.contains { $0.language == .english })
    }

    @Test @MainActor func addressingLearnerTurnSpeaksSentenceChunks() async throws {
        let tutor = TutorEngine(
            llm: MockLLMService(firstTokenDelay: .milliseconds(5), tokenDelay: .milliseconds(1)),
            uiFlushInterval: .milliseconds(8),
            restorePersistedLevel: false
        )
        let player = MockSpeechPlayer()
        let session = VoiceConversationSession(
            tutor: tutor,
            player: player,
            speakGreetingOnStart: false,
            usesLiveAudio: false
        )
        await session.start()

        await session.handleRecognizedUtterance("你好")

        let chinese = player.spokenSegments.filter { $0.language == .chinese }.map(\.text)
        #expect(chinese.contains("你好！") || chinese.contains { $0.contains("中文老师") })
        #expect(player.spokenSegments.contains { $0.language == .english })
    }
}
