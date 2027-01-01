import Foundation
import SwiftData
import Testing
@testable import Laoshi

struct ReviewSpeechTests {
    @Test @MainActor func reviewQuizSpeaksChineseThenEnglishThenChinese() async throws {
        let tutor = TutorEngine(
            llm: MockLLMService(firstTokenDelay: .milliseconds(5), tokenDelay: .milliseconds(1)),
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

        // Same order as ReviewUtterance.spokenSegments for a quiz prompt.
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

    @Test @MainActor func sayingReviewSpeaksQuizSegmentsInVoiceOrder() async throws {
        let container = try LaoshiStore.makeContainer(inMemory: true)
        let context = ModelContext(container)
        context.insert(
            KnownWord(
                hanzi: "饿",
                pinyin: "è",
                english: "hungry",
                timesSeen: 1,
                dueDate: Date().addingTimeInterval(-5)
            )
        )
        try context.save()

        let tutor = TutorEngine(
            llm: MockLLMService(firstTokenDelay: .milliseconds(5), tokenDelay: .milliseconds(1)),
            modelContext: context,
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

        await session.handleRecognizedUtterance("复习")

        let review = try #require(tutor.lastReviewUtterance)
        #expect(review.spokenSegments.map(\.language) == [.chinese, .english, .chinese])
        #expect(review.spokenSegments.map(\.text) == ["我们复习。", "hungry", "用中文怎么说？"])
        #expect(player.spokenSegments.map(\.text) == review.spokenSegments.map(\.text))
        #expect(player.spokenSegments.map(\.language) == [.chinese, .english, .chinese])
        #expect(player.spokenVoices == ["zh-CN", "en-US", "zh-CN"])
        #expect(!tutor.isGenerating)
    }
}
