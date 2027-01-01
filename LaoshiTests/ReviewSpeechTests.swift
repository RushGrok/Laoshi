import Testing
@testable import Laoshi

struct ReviewSpeechTests {
    @Test @MainActor func reviewQuizSpeaksChineseThenEnglishThenChinese() async throws {
        let tutor = TutorEngine(
            llm: MockLLMService(firstTokenDelay: .milliseconds(5), tokenDelay: .milliseconds(1)),
            restorePersistedLevel: false
        )
        let player = MockSpeechPlayer()
        let session = ConversationSession(
            tutor: tutor,
            player: player,
            speakGreetingOnStart: false,
            usesLiveAudio: false
        )
        await session.start()

        // Same order as sprint 9 ReviewUtterance.spokenSegments for a quiz prompt.
        let quiz = [
            SpokenSegment(language: .chinese, text: "我们复习。"),
            SpokenSegment(language: .english, text: "hungry"),
            SpokenSegment(language: .chinese, text: "用中文怎么说？")
        ]
        await session.speakOrderedSegments(quiz)

        #expect(player.spokenSegments.map(\.text) == [
            "我们复习。",
            "hungry",
            "用中文怎么说？"
        ])
        #expect(player.spokenSegments.map(\.language) == [
            .chinese,
            .english,
            .chinese
        ])
        #expect(player.spokenVoices == ["zh-CN", "en-US", "zh-CN"])
    }
}
