import Foundation
import SwiftData

/// One due word the tutor should weave into the next turn.
struct TeachingWord: Sendable, Equatable {
    var hanzi: String
    var pinyin: String
    var english: String
    var dueDate: Date
}

/// One unresolved mistake the tutor should follow up.
struct TeachingMistake: Sendable, Equatable {
    var text: String
    var correction: String
    var relatedHanzi: [String]
    var pattern: String
    var repeatCount: Int
}

/// Compact plan for one tutor turn. Sized for the 0.5B prompt budget.
struct TeachingPlan: Sendable, Equatable {
    var dueWords: [TeachingWord]
    var mistakes: [TeachingMistake]
    /// One or two short lines PromptBuilder can drop into the system prompt.
    var practiceHint: String

    var promptKnownWords: [PromptKnownWord] {
        dueWords.map { PromptKnownWord(hanzi: $0.hanzi, pinyin: $0.pinyin, english: $0.english) }
    }

    var promptMistakes: [PromptMistake] {
        mistakes.map { PromptMistake(text: $0.text, correction: $0.correction) }
    }

    static let empty = TeachingPlan(dueWords: [], mistakes: [], practiceHint: "")
}

enum TeachingPlanBudget {
    static func dueWordLimit(for model: ModelChoice) -> Int {
        switch model {
        case .qwen0_5B: return 2
        case .qwen1_5B: return 3
        }
    }

    static func mistakeLimit(for model: ModelChoice) -> Int {
        switch model {
        case .qwen0_5B: return 1
        case .qwen1_5B: return 2
        }
    }
}

/// Picks a few due words and unresolved mistakes for the next conversation turn.
enum TeachingPlanProvider {
    static func plan(
        in context: ModelContext,
        model: ModelChoice = .default,
        now: Date = .now
    ) throws -> TeachingPlan {
        let words = try fetchDueWords(
            in: context,
            now: now,
            limit: TeachingPlanBudget.dueWordLimit(for: model)
        )
        let mistakes = try fetchOpenMistakes(
            in: context,
            limit: TeachingPlanBudget.mistakeLimit(for: model)
        )
        return TeachingPlan(
            dueWords: words,
            mistakes: mistakes,
            practiceHint: hint(words: words, mistakes: mistakes)
        )
    }

    static func hint(words: [TeachingWord], mistakes: [TeachingMistake]) -> String {
        var parts: [String] = []
        if let word = words.first {
            let gloss = word.english.isEmpty ? word.hanzi : "\(word.hanzi) (\(word.english))"
            parts.append("Ask the learner to use \(gloss) in a sentence.")
        }
        if words.count > 1, let second = words.dropFirst().first {
            parts.append("Also try to use \(second.hanzi).")
        }
        if let mistake = mistakes.first {
            parts.append("Watch for \(mistake.text) -> \(mistake.correction).")
        }
        guard !parts.isEmpty else { return "" }
        return "Practice: " + parts.joined(separator: " ")
    }

    static func fetchDueWords(in context: ModelContext, now: Date, limit: Int) throws -> [TeachingWord] {
        let due = now
        var descriptor = FetchDescriptor<KnownWord>(
            predicate: #Predicate { $0.dueDate <= due },
            sortBy: [SortDescriptor(\.dueDate)]
        )
        descriptor.fetchLimit = max(limit, 0)
        return try context.fetch(descriptor).map {
            TeachingWord(hanzi: $0.hanzi, pinyin: $0.pinyin, english: $0.english, dueDate: $0.dueDate)
        }
    }

    static func fetchOpenMistakes(in context: ModelContext, limit: Int) throws -> [TeachingMistake] {
        var descriptor = FetchDescriptor<Mistake>(
            predicate: #Predicate { $0.resolved == false },
            sortBy: [
                SortDescriptor(\.repeatCount, order: .reverse),
                SortDescriptor(\.date, order: .reverse)
            ]
        )
        descriptor.fetchLimit = max(limit, 0)
        return try context.fetch(descriptor).map {
            TeachingMistake(
                text: $0.text,
                correction: $0.correction,
                relatedHanzi: $0.relatedHanziList,
                pattern: $0.pattern,
                repeatCount: $0.repeatCount
            )
        }
    }
}
