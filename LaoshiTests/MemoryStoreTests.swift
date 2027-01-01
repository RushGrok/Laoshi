import Foundation
import SwiftData
import Testing
@testable import Laoshi

struct MemoryStoreTests {
    @Test @MainActor func progressCountsKnownDueAndStreak() throws {
        let container = try LaoshiStore.makeContainer(inMemory: true)
        let context = ModelContext(container)
        let store = MemoryStore(context: context)
        let now = Date()

        try store.recordTurn(
            LearnerTurnScore(
                learnerText: "你好",
                words: [WordAttempt(hanzi: "你好", pinyin: "nǐ hǎo", english: "hello", correct: true)]
            ),
            now: now
        )

        let progress = try store.progress(now: now)
        #expect(progress.wordsKnown == 1)
        #expect(progress.streak == 1)
        #expect(progress.dueToday >= 0)
    }

    @Test @MainActor func persistsConversationTurns() throws {
        let container = try LaoshiStore.makeContainer(inMemory: true)
        let store = MemoryStore(context: ModelContext(container))
        try store.appendTurn(speaker: .learner, hanzi: "你好", learnerText: "你好")
        try store.appendTurn(speaker: .laoshi, hanzi: "你好！", pinyin: "Nǐ hǎo!", english: "Hi!")

        let sessions = try store.recentSessions()
        #expect(sessions.count == 1)
        #expect(sessions.first?.turns.count == 2)
        #expect(sessions.first?.turns.contains { $0.learnerText == "你好" } == true)
    }

    @Test @MainActor func toneHooksStayEmptyUntilSprintEight() throws {
        let container = try LaoshiStore.makeContainer(inMemory: true)
        let store = MemoryStore(context: ModelContext(container))
        #expect(try store.toneStats().isEmpty)

        try store.recordToneAttempt(tone: 3, correct: false)
        try store.recordTonePairAttempt(first: 3, second: 3, correct: true)
        let stats = try store.toneStats()
        #expect(stats.count == 2)
        #expect(stats.contains { $0.key == "tone:3" && $0.errorCount == 1 })
        #expect(stats.contains { $0.key == "pair:3-3" && $0.errorCount == 0 })
    }

    @Test func levelAdjusterHoldsPromotionWhenMistakesKeepRepeating() {
        let adjuster = LevelAdjuster()
        let recent = Array(repeating: true, count: 8)
        let progress = LearnerProgressSnapshot(
            wordsKnown: 12,
            dueToday: 2,
            streak: 3,
            longestStreak: 3,
            topMistakes: [
                TeachingMistake(
                    text: "我是饿",
                    correction: "我饿了",
                    relatedHanzi: ["饿"],
                    pattern: "shi-with-adjective",
                    repeatCount: 3
                )
            ],
            toneStats: []
        )
        let held = adjuster.adjustedLevel(
            current: .beginner,
            recent: recent,
            turnsSinceChange: 8,
            progress: progress
        )
        #expect(held == .beginner)

        let promoted = adjuster.adjustedLevel(
            current: .beginner,
            recent: recent,
            turnsSinceChange: 8,
            progress: .empty
        )
        #expect(promoted == .intermediate)
    }
}
