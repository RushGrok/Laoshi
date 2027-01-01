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
        try resolveMistakes(using: score, in: context)
        try context.save()
    }

    static func logMistake(text: String, correction: String, in context: ModelContext) throws {
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCorrection = correction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedText.isEmpty, !trimmedCorrection.isEmpty else { return }
        guard trimmedText != trimmedCorrection else { return }

        let related = MistakeLinker.relatedHanzi(
            text: trimmedText,
            correction: trimmedCorrection,
            knownHanzi: try knownHanzi(in: context)
        )
        let pattern = MistakeLinker.pattern(text: trimmedText, correction: trimmedCorrection)

        if let existing = try fetchMistake(text: trimmedText, correction: trimmedCorrection, in: context) {
            existing.repeatCount += 1
            existing.date = .now
            existing.resolved = false
            existing.resolvedAt = nil
            if existing.relatedHanzi.isEmpty {
                existing.relatedHanzi = related.joined(separator: ",")
            }
            if existing.pattern.isEmpty {
                existing.pattern = pattern
            }
        } else {
            context.insert(
                Mistake(
                    text: trimmedText,
                    correction: trimmedCorrection,
                    relatedHanzi: related.joined(separator: ","),
                    pattern: pattern,
                    repeatCount: 1
                )
            )
        }
    }

    /// Correct use raises `timesCorrect`. Any use raises `timesSeen`.
    /// Conversation grading advances SM-2 only for a due pass, and lapses at most
    /// once per word per day. Spoken review passes `updateSchedule: false` and
    /// applies its own grade afterward.
    static func recordWord(
        _ word: WordAttempt,
        in context: ModelContext,
        now: Date = .now,
        updateSchedule: Bool = true
    ) throws {
        let hanzi = word.hanzi.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !hanzi.isEmpty else { return }

        if let existing = try fetchWord(hanzi: hanzi, in: context) {
            existing.timesSeen += 1
            if word.correct {
                existing.timesCorrect += 1
            }
            existing.lastSeen = now
            if existing.pinyin.isEmpty, !word.pinyin.isEmpty {
                existing.pinyin = word.pinyin
            }
            if existing.english.isEmpty, !word.english.isEmpty {
                existing.english = word.english
            }
            if updateSchedule {
                existing.applyConversation(correct: word.correct, now: now)
            }
        } else {
            let created = KnownWord(
                hanzi: hanzi,
                pinyin: word.pinyin,
                english: word.english,
                timesSeen: 1,
                timesCorrect: word.correct ? 1 : 0,
                lastSeen: now,
                dueDate: now
            )
            if updateSchedule {
                created.applyConversation(correct: word.correct, now: now)
            }
            context.insert(created)
        }
    }

    /// Marks unresolved mistakes resolved when the learner later produces the correction.
    static func resolveMistakes(using score: LearnerTurnScore, in context: ModelContext, now: Date = .now) throws {
        let spoken = MistakeLinker.normalize(score.learnerText)
        guard !spoken.isEmpty else { return }

        let open = try fetchUnresolvedMistakes(in: context, limit: 40)
        for mistake in open {
            let correction = MistakeLinker.normalize(mistake.correction)
            guard !correction.isEmpty else { continue }
            let reusedCorrection = spoken == correction || spoken.contains(correction)
            let reusedLinkedWord = score.wasCorrect && mistake.relatedHanziList.contains { hanzi in
                spoken.contains(MistakeLinker.normalize(hanzi))
            }
            if reusedCorrection || reusedLinkedWord {
                mistake.resolved = true
                mistake.resolvedAt = now
            }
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

    static func fetchWord(hanzi: String, in context: ModelContext) throws -> KnownWord? {
        let target = hanzi
        var descriptor = FetchDescriptor<KnownWord>(
            predicate: #Predicate { $0.hanzi == target }
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private static func fetchMistake(text: String, correction: String, in context: ModelContext) throws -> Mistake? {
        let targetText = text
        let targetCorrection = correction
        var descriptor = FetchDescriptor<Mistake>(
            predicate: #Predicate { $0.text == targetText && $0.correction == targetCorrection }
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private static func fetchUnresolvedMistakes(in context: ModelContext, limit: Int) throws -> [Mistake] {
        var descriptor = FetchDescriptor<Mistake>(
            predicate: #Predicate { $0.resolved == false },
            sortBy: [SortDescriptor(\.date, order: .reverse)]
        )
        descriptor.fetchLimit = limit
        return try context.fetch(descriptor)
    }

    private static func knownHanzi(in context: ModelContext) throws -> [String] {
        var descriptor = FetchDescriptor<KnownWord>(
            sortBy: [SortDescriptor(\.lastSeen, order: .reverse)]
        )
        descriptor.fetchLimit = 80
        return try context.fetch(descriptor).map(\.hanzi)
    }
}
