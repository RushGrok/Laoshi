import Foundation
import SwiftData

/// Language Voice should use for one review segment.
enum SpokenLanguage: String, Sendable, Equatable {
    case chinese = "zh-CN"
    case english = "en-US"
}

/// One spoken chunk. Voice speaks `spokenSegments` in array order.
struct SpokenSegment: Sendable, Equatable {
    var language: SpokenLanguage
    var text: String
}

/// One speakable review step. `hanzi` is pure Chinese for the zh-CN voice and
/// the chat bubble. The English gloss lives in `englishGloss` so it is not
/// mixed into the Chinese string.
struct ReviewUtterance: Sendable, Equatable {
    var hanzi: String
    var pinyin: String
    /// Full English caption for the bubble.
    var english: String
    /// English word being quizzed, for example "hungry". Empty when idle.
    var englishGloss: String
    /// Ordered speech: Chinese, then the English gloss, then the Chinese ask.
    var spokenSegments: [SpokenSegment]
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
        englishGloss: "",
        spokenSegments: [],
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
            return Self.line(
                hanzi: "今天没有要复习的词。我们聊天吧。",
                english: "Nothing is due today. Let's just talk.",
                isActive: false,
                isComplete: true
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

        return ReviewUtterance(
            hanzi: "再试一次。",
            pinyin: PinyinGenerator.pinyin(for: "再试一次。"),
            english: "Try again.",
            englishGloss: current.english,
            spokenSegments: [
                SpokenSegment(language: .chinese, text: "再试一次。")
            ],
            expectedHanzi: current.hanzi,
            expectedPinyin: current.pinyin,
            expectedEnglish: current.english,
            isActive: true,
            isComplete: false,
            lastScore: scored
        )
    }

    func stop() -> ReviewUtterance {
        isActive = false
        queue = []
        current = nil
        return Self.line(
            hanzi: "复习结束。我们继续聊天吧。",
            english: "Review is done. Let's keep talking.",
            isActive: false,
            isComplete: true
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
            return Self.line(
                hanzi: "\(prefixHanzi)复习完了。",
                english: "\(prefixEnglish) That's the review.",
                isActive: false,
                isComplete: true,
                lastScore: lastScore
            )
        }

        let next = queue.removeFirst()
        current = next
        let gloss = next.english.trimmingCharacters(in: .whitespacesAndNewlines)
        let hanzi = "\(prefixHanzi)用中文怎么说？"
        var segments = [
            SpokenSegment(language: .chinese, text: prefixHanzi)
        ]
        if !gloss.isEmpty {
            segments.append(SpokenSegment(language: .english, text: gloss))
        }
        segments.append(SpokenSegment(language: .chinese, text: "用中文怎么说？"))
        return ReviewUtterance(
            hanzi: hanzi,
            pinyin: PinyinGenerator.pinyin(for: hanzi),
            english: gloss.isEmpty
                ? "\(prefixEnglish) How do you say this in Chinese?"
                : "\(prefixEnglish) How do you say \(gloss) in Chinese?",
            englishGloss: gloss,
            spokenSegments: segments,
            expectedHanzi: next.hanzi,
            expectedPinyin: next.pinyin,
            expectedEnglish: next.english,
            isActive: true,
            isComplete: false,
            lastScore: lastScore
        )
    }

    private static func line(
        hanzi: String,
        english: String,
        isActive: Bool,
        isComplete: Bool,
        lastScore: ReviewScore? = nil
    ) -> ReviewUtterance {
        ReviewUtterance(
            hanzi: hanzi,
            pinyin: PinyinGenerator.pinyin(for: hanzi),
            english: english,
            englishGloss: "",
            spokenSegments: [
                SpokenSegment(language: .chinese, text: hanzi),
                SpokenSegment(language: .english, text: english)
            ],
            expectedHanzi: nil,
            expectedPinyin: "",
            expectedEnglish: "",
            isActive: isActive,
            isComplete: isComplete,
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
