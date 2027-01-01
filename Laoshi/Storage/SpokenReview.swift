import Foundation
import SwiftData

/// One speakable review step. Voice can read `hanzi` and `english` aloud.
struct ReviewUtterance: Sendable, Equatable {
    var hanzi: String
    var pinyin: String
    var english: String
    /// Word currently being quizzed. Nil when the session is idle or finished.
    var expectedHanzi: String?
    var expectedPinyin: String
    var expectedEnglish: String
    var isActive: Bool
    var isComplete: Bool
    var lastScore: ReviewScore?

    static let idle = ReviewUtterance(
        hanzi: "",
        pinyin: "",
        english: "",
        expectedHanzi: nil,
        expectedPinyin: "",
        expectedEnglish: "",
        isActive: false,
        isComplete: false,
        lastScore: nil
    )
}

/// Spoken review: Laoshi says the English, the learner answers in Chinese,
/// and the SRS updates from the recognized text.
@MainActor
final class SpokenReviewSession {
    private(set) var isActive = false
    private var queue: [TeachingWord] = []
    private var current: TeachingWord?
    private let fetchLimit: Int

    init(fetchLimit: Int = 8) {
        self.fetchLimit = fetchLimit
    }

    /// Starts a quiz of due words. Returns the first spoken prompt.
    func start(in context: ModelContext, now: Date = .now) throws -> ReviewUtterance {
        queue = try TeachingPlanProvider.fetchDueWords(in: context, now: now, limit: fetchLimit)
        isActive = true
        current = nil
        if queue.isEmpty {
            isActive = false
            return ReviewUtterance(
                hanzi: "今天没有要复习的词。我们聊天吧。",
                pinyin: PinyinGenerator.pinyin(for: "今天没有要复习的词。我们聊天吧。"),
                english: "Nothing is due today. Let's just talk.",
                expectedHanzi: nil,
                expectedPinyin: "",
                expectedEnglish: "",
                isActive: false,
                isComplete: true,
                lastScore: nil
            )
        }
        return advancePrompt(prefixHanzi: "我们复习。", prefixEnglish: "Let's review.")
    }

    /// Scores the recognized answer, updates SRS, and returns feedback plus the next prompt.
    func submit(
        recognized: String,
        in context: ModelContext,
        now: Date = .now
    ) throws -> ReviewUtterance {
        guard isActive, let current else {
            return .idle
        }

        if ReviewCue.isStop(recognized) {
            return stop()
        }

        let scored = ReviewScorer.score(
            recognized: recognized,
            expectedHanzi: current.hanzi,
            expectedPinyin: current.pinyin
        )
        try apply(score: scored, word: current, in: context, now: now)
        try context.save()

        if scored.correct {
            return advancePrompt(
                prefixHanzi: "很好！",
                prefixEnglish: "Good!",
                lastScore: scored
            )
        }

        let pinyin = current.pinyin.isEmpty ? PinyinGenerator.pinyin(for: current.hanzi) : current.pinyin
        let retry = ReviewUtterance(
            hanzi: "再试一次。\(current.hanzi)。\(pinyin)。",
            pinyin: PinyinGenerator.pinyin(for: "再试一次。"),
            english: "Try again. It's \(current.english.isEmpty ? current.hanzi : current.english).",
            expectedHanzi: current.hanzi,
            expectedPinyin: current.pinyin,
            expectedEnglish: current.english,
            isActive: true,
            isComplete: false,
            lastScore: scored
        )
        return retry
    }

    func stop() -> ReviewUtterance {
        isActive = false
        queue = []
        current = nil
        return ReviewUtterance(
            hanzi: "复习结束。我们继续聊天吧。",
            pinyin: PinyinGenerator.pinyin(for: "复习结束。我们继续聊天吧。"),
            english: "Review is done. Let's keep talking.",
            expectedHanzi: nil,
            expectedPinyin: "",
            expectedEnglish: "",
            isActive: false,
            isComplete: true,
            lastScore: nil
        )
    }

    private func advancePrompt(
        prefixHanzi: String,
        prefixEnglish: String,
        lastScore: ReviewScore? = nil
    ) -> ReviewUtterance {
        guard !queue.isEmpty else {
            isActive = false
            current = nil
            return ReviewUtterance(
                hanzi: "\(prefixHanzi)复习完了。",
                pinyin: PinyinGenerator.pinyin(for: "\(prefixHanzi)复习完了。"),
                english: "\(prefixEnglish) That's the review.",
                expectedHanzi: nil,
                expectedPinyin: "",
                expectedEnglish: "",
                isActive: false,
                isComplete: true,
                lastScore: lastScore
            )
        }

        let next = queue.removeFirst()
        current = next
        let gloss = next.english.isEmpty ? next.hanzi : next.english
        let hanzi = "\(prefixHanzi) \(gloss)，用中文怎么说？"
        return ReviewUtterance(
            hanzi: hanzi,
            pinyin: PinyinGenerator.pinyin(for: hanzi),
            english: "\(prefixEnglish) How do you say \(gloss) in Chinese?",
            expectedHanzi: next.hanzi,
            expectedPinyin: next.pinyin,
            expectedEnglish: next.english,
            isActive: true,
            isComplete: false,
            lastScore: lastScore
        )
    }

    private func apply(
        score: ReviewScore,
        word: TeachingWord,
        in context: ModelContext,
        now: Date
    ) throws {
        try CorrectionLogger.recordWord(
            WordAttempt(
                hanzi: word.hanzi,
                pinyin: word.pinyin,
                english: word.english,
                correct: score.correct
            ),
            in: context,
            now: now,
            updateSchedule: false
        )
        if let stored = try CorrectionLogger.fetchWord(hanzi: word.hanzi, in: context) {
            stored.apply(grade: score.grade, now: now)
        }
    }
}
