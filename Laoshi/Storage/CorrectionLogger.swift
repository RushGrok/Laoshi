import Foundation
import SwiftData

/// One word the learner produced in a turn.
struct WordAttempt: Sendable, Equatable {
    var hanzi: String
    var pinyin: String
    var english: String
    var correct: Bool

    init(hanzi: String, pinyin: String = "", english: String = "", correct: Bool) {
        self.hanzi = hanzi
        self.pinyin = pinyin
        self.english = english
        self.correct = correct
    }
}

/// Result of scoring one learner turn. TutorEngine can fill this later from
/// the parsed `TutorReply` without this logger knowing about the engine.
struct LearnerTurnScore: Sendable, Equatable {
    var learnerText: String
    var correction: String?
    var words: [WordAttempt]

    init(learnerText: String, correction: String? = nil, words: [WordAttempt] = []) {
        self.learnerText = learnerText
        self.correction = correction
        self.words = words
    }

    var wasCorrect: Bool {
        let trimmedCorrection = correction?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmedCorrection.isEmpty { return true }
        return trimmedCorrection == learnerText.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Standalone Mistake / KnownWord updates. Does not touch TutorEngine.
enum CorrectionLogger {
    /// Logs a mistake when the modeled form differs from what the learner said,
    /// then updates KnownWord rows for each scored word.
    static func record(_ score: LearnerTurnScore, in context: ModelContext) throws {
        if !score.wasCorrect, let correction = score.correction {
            try logMistake(text: score.learnerText, correction: correction, in: context)
        }
        for word in score.words {
            try recordWord(word, in: context)
        }
        try context.save()
    }

    static func logMistake(text: String, correction: String, in context: ModelContext) throws {
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCorrection = correction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedText.isEmpty, !trimmedCorrection.isEmpty else { return }
        guard trimmedText != trimmedCorrection else { return }
        context.insert(Mistake(text: trimmedText, correction: trimmedCorrection))
    }

    /// Correct use raises `timesCorrect`. Any use raises `timesSeen`.
    static func recordWord(_ word: WordAttempt, in context: ModelContext) throws {
        let hanzi = word.hanzi.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !hanzi.isEmpty else { return }

        if let existing = try fetchWord(hanzi: hanzi, in: context) {
            existing.timesSeen += 1
            if word.correct {
                existing.timesCorrect += 1
            }
            existing.lastSeen = .now
            if existing.pinyin.isEmpty, !word.pinyin.isEmpty {
                existing.pinyin = word.pinyin
            }
            if existing.english.isEmpty, !word.english.isEmpty {
                existing.english = word.english
            }
        } else {
            context.insert(
                KnownWord(
                    hanzi: hanzi,
                    pinyin: word.pinyin,
                    english: word.english,
                    timesSeen: 1,
                    timesCorrect: word.correct ? 1 : 0
                )
            )
        }
    }

    /// Builds a score from the learner utterance and a parsed tutor reply.
    static func score(learnerText: String, reply: TutorReply, words: [WordAttempt] = []) -> LearnerTurnScore {
        let correction = reply.correction.trimmingCharacters(in: .whitespacesAndNewlines)
        return LearnerTurnScore(
            learnerText: learnerText,
            correction: correction.isEmpty ? nil : correction,
            words: words
        )
    }

    private static func fetchWord(hanzi: String, in context: ModelContext) throws -> KnownWord? {
        let target = hanzi
        var descriptor = FetchDescriptor<KnownWord>(
            predicate: #Predicate { $0.hanzi == target }
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }
}
