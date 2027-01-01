import Foundation
import SwiftData
import Testing
@testable import Laoshi

struct ReviewScoringTests {
    @Test func exactHanziIsAnEasyMatch() {
        let score = ReviewScorer.score(recognized: "饿", expectedHanzi: "饿", expectedPinyin: "è")
        #expect(score.correct)
        #expect(score.matchKind == .hanzi)
        #expect(score.grade == .easy)
    }

    @Test func hanziInsideASentenceStillCounts() {
        let score = ReviewScorer.score(recognized: "我饿了", expectedHanzi: "饿", expectedPinyin: "è")
        #expect(score.correct)
        #expect(score.matchKind == .hanzi)
        #expect(score.grade == .good)
    }

    @Test func toneInsensitivePinyinIsAFallback() {
        let score = ReviewScorer.score(recognized: "e", expectedHanzi: "饿", expectedPinyin: "è")
        #expect(score.correct)
        #expect(score.matchKind == .pinyin)
        #expect(score.grade == .hard)
    }

    @Test func numberedPinyinAlsoMatches() {
        let score = ReviewScorer.score(recognized: "e4", expectedHanzi: "饿", expectedPinyin: "è")
        #expect(score.correct)
        #expect(score.matchKind == .pinyin)
    }

    @Test func wrongAnswerMisses() {
        let score = ReviewScorer.score(recognized: "忙", expectedHanzi: "饿", expectedPinyin: "è")
        #expect(!score.correct)
        #expect(score.matchKind == .miss)
        #expect(score.grade == .again)
    }

    @Test func reviewCuesMatchEnglishAndChinese() {
        #expect(ReviewCue.isStart("let's review"))
        #expect(ReviewCue.isStart("Let's review!"))
        #expect(ReviewCue.isStart("复习"))
        #expect(ReviewCue.isStart("我们复习"))
        #expect(!ReviewCue.isStart("你好"))
        #expect(ReviewCue.isStop("结束复习"))
    }

    @Test @MainActor func spokenReviewScoresAndAdvances() throws {
        let container = try LaoshiStore.makeContainer(inMemory: true)
        let context = ModelContext(container)
        let now = Date()
        context.insert(
            KnownWord(hanzi: "饿", pinyin: "è", english: "hungry", timesSeen: 1, dueDate: now.addingTimeInterval(-5))
        )
        context.insert(
            KnownWord(hanzi: "忙", pinyin: "máng", english: "busy", timesSeen: 1, dueDate: now.addingTimeInterval(-4))
        )
        try context.save()

        let session = SpokenReviewSession()
        let first = try session.start(in: context, now: now)
        #expect(first.isActive)
        #expect(first.expectedHanzi == "饿" || first.expectedHanzi == "忙")
        #expect(first.english.contains("How do you say"))
        #expect(!first.hanzi.contains("hungry"))
        #expect(!first.hanzi.contains("busy"))
        #expect(first.hanzi.contains("用中文怎么说"))
        #expect(first.englishGloss == "hungry" || first.englishGloss == "busy")
        #expect(first.spokenSegments.map(\.language) == [.chinese, .english, .chinese])
        #expect(first.spokenSegments[1].text == first.englishGloss)
        #expect(first.spokenSegments[2].text == "用中文怎么说？")

        let expected = first.expectedHanzi ?? ""
        let missed = try session.submit(recognized: "不对", in: context, now: now)
        #expect(missed.lastScore?.correct == false)
        #expect(missed.expectedHanzi == expected)
        #expect(missed.hanzi == "再试一次。")
        #expect(!missed.hanzi.contains(expected))
        #expect(session.isActive)

        let hit = try session.submit(recognized: expected, in: context, now: now)
        #expect(hit.lastScore?.correct == true)
        #expect(hit.expectedHanzi != expected)

        let word = try CorrectionLogger.fetchWord(hanzi: expected, in: context)
        #expect((word?.repetitions ?? 0) >= 1)
        #expect((word?.dueDate ?? now) > now)
    }
}
