import Foundation

/// One prior chat turn. Field names match ChatMessage from sprint 4 so wiring
/// can copy hanzi / pinyin / english without reparsing a combined caption.
struct PromptTurn: Sendable, Equatable {
    enum Speaker: String, Sendable, Equatable {
        case learner
        case laoshi
    }

    var speaker: Speaker
    var hanzi: String
    var pinyin: String
    var english: String

    init(
        speaker: Speaker,
        hanzi: String,
        pinyin: String = "",
        english: String = ""
    ) {
        self.speaker = speaker
        self.hanzi = hanzi
        self.pinyin = pinyin
        self.english = english
    }
}

/// Snapshot of a KnownWord row. PromptBuilder stays free of SwiftData.
struct PromptKnownWord: Sendable, Equatable {
    var hanzi: String
    var pinyin: String
    var english: String

    init(hanzi: String, pinyin: String = "", english: String = "") {
        self.hanzi = hanzi
        self.pinyin = pinyin
        self.english = english
    }
}

/// Snapshot of a Mistake row.
struct PromptMistake: Sendable, Equatable {
    var text: String
    var correction: String

    init(text: String, correction: String) {
        self.text = text
        self.correction = correction
    }
}

struct PromptContext: Sendable, Equatable {
    var level: LearnerLevel
    var model: ModelChoice
    /// Oldest first.
    var knownWords: [PromptKnownWord]
    /// Oldest first.
    var mistakes: [PromptMistake]
    /// Oldest first. Does not include the current learner utterance.
    var history: [PromptTurn]
    var learnerUtterance: String

    init(
        level: LearnerLevel = .default,
        model: ModelChoice = .default,
        knownWords: [PromptKnownWord] = [],
        mistakes: [PromptMistake] = [],
        history: [PromptTurn] = [],
        learnerUtterance: String
    ) {
        self.level = level
        self.model = model
        self.knownWords = knownWords
        self.mistakes = mistakes
        self.history = history
        self.learnerUtterance = learnerUtterance
    }
}

struct BuiltPrompt: Sendable, Equatable {
    var system: String
    var user: String
    /// Full Qwen2.5-Instruct chat template, ready for `LLMService.generate`.
    var rendered: String
    var estimatedTokens: Int
    var tokenBudget: Int
    var keptHistoryTurns: Int
    var keptKnownWords: Int
    var keptMistakes: Int
}

/// Builds compact tutor prompts for Qwen2.5-Instruct 0.5B and 1.5B.
enum PromptBuilder {
    static func tokenBudget(for model: ModelChoice) -> Int {
        switch model {
        case .qwen0_5B:
            return 384
        case .qwen1_5B:
            return 768
        }
    }

    static func build(_ context: PromptContext) -> BuiltPrompt {
        let budget = tokenBudget(for: context.model)
        var history = Array(context.history.suffix(maxHistoryTurns(for: context.model)))
        var words = Array(context.knownWords.suffix(maxKnownWords(for: context.model)))
        var mistakes = Array(context.mistakes.suffix(maxMistakes(for: context.model)))

        var built = assemble(
            context: context,
            history: history,
            words: words,
            mistakes: mistakes,
            budget: budget
        )

        while built.estimatedTokens > budget {
            if history.count > 2 {
                history.removeFirst()
            } else if words.count > 4 {
                words.removeFirst()
            } else if mistakes.count > 1 {
                mistakes.removeFirst()
            } else if !history.isEmpty {
                history.removeFirst()
            } else if !words.isEmpty {
                words.removeFirst()
            } else if !mistakes.isEmpty {
                mistakes.removeFirst()
            } else {
                break
            }
            built = assemble(
                context: context,
                history: history,
                words: words,
                mistakes: mistakes,
                budget: budget
            )
        }

        return built
    }

    /// Renders messages with the Qwen2.5-Instruct chat template and a trailing
    /// assistant generation prompt.
    static func renderQwenTemplate(
        system: String,
        turns: [(role: String, content: String)]
    ) -> String {
        var blocks: [String] = [
            "<|im_start|>system\n\(system)<|im_end|>"
        ]
        for turn in turns {
            blocks.append("<|im_start|>\(turn.role)\n\(turn.content)<|im_end|>")
        }
        blocks.append("<|im_start|>assistant\n")
        return blocks.joined(separator: "\n")
    }

    private static func assemble(
        context: PromptContext,
        history: [PromptTurn],
        words: [PromptKnownWord],
        mistakes: [PromptMistake],
        budget: Int
    ) -> BuiltPrompt {
        let system = systemPrompt(
            level: context.level,
            words: words,
            mistakes: mistakes
        )
        let user = userPrompt(utterance: context.learnerUtterance, level: context.level)

        var turns: [(role: String, content: String)] = history.map { turn in
            (role: turn.speaker == .learner ? "user" : "assistant",
             content: historyContent(for: turn, level: context.level))
        }
        turns.append((role: "user", content: user))

        let rendered = renderQwenTemplate(system: system, turns: turns)
        return BuiltPrompt(
            system: system,
            user: user,
            rendered: rendered,
            estimatedTokens: TokenEstimator.estimate(rendered),
            tokenBudget: budget,
            keptHistoryTurns: history.count,
            keptKnownWords: words.count,
            keptMistakes: mistakes.count
        )
    }

    static func systemPrompt(
        level: LearnerLevel,
        words: [PromptKnownWord],
        mistakes: [PromptMistake]
    ) -> String {
        var lines: [String] = [
            "You are Laoshi, a kind Mandarin tutor.",
            "Level: \(level.rawValue)."
        ]
        lines.append(contentsOf: scaffoldingLines(for: level))
        lines.append("If the learner errs: show the correct form, explain in one short line, ask them to try again.")
        lines.append("Never shame the learner.")

        if !words.isEmpty {
            let listed = words.map(formatWord).joined(separator: "; ")
            lines.append("Known words: \(listed)")
        }
        if !mistakes.isEmpty {
            let listed = mistakes.map { "\($0.text) -> \($0.correction)" }.joined(separator: "; ")
            lines.append("Recent mistakes: \(listed)")
        }
        return lines.joined(separator: "\n")
    }

    static func userPrompt(utterance: String, level: LearnerLevel) -> String {
        let said = utterance.trimmingCharacters(in: .whitespacesAndNewlines)
        switch level {
        case .beginner:
            return "Learner: \(said)\nReply with HANZI, PINYIN, and ENGLISH lines."
        case .intermediate:
            return "Learner: \(said)\nReply with HANZI and PINYIN lines."
        case .advanced:
            return "Learner: \(said)\nReply with a HANZI line."
        }
    }

    private static func scaffoldingLines(for level: LearnerLevel) -> [String] {
        switch level {
        case .beginner:
            return [
                "Use short phrases. Teach tones first. Speak slowly.",
                "Always reply in exactly this format:",
                "HANZI: <characters>",
                "PINYIN: <pinyin with tone marks>",
                "ENGLISH: <English>",
                "Keep HANZI to one or two short sentences."
            ]
        case .intermediate:
            return [
                "Use short sentences. English scaffolding comes off.",
                "Reply in this format:",
                "HANZI: <characters>",
                "PINYIN: <pinyin with tone marks>",
                "Add ENGLISH only if the learner is stuck.",
                "Keep HANZI to two short sentences."
            ]
        case .advanced:
            return [
                "Use longer, natural Chinese. Pinyin scaffolding comes off.",
                "Reply in this format:",
                "HANZI: <characters>",
                "Add PINYIN only for a new or hard word.",
                "Skip ENGLISH unless the learner asks."
            ]
        }
    }

    private static func historyContent(for turn: PromptTurn, level: LearnerLevel) -> String {
        switch turn.speaker {
        case .learner:
            return turn.hanzi
        case .laoshi:
            switch level {
            case .beginner:
                var lines = ["HANZI: \(turn.hanzi)"]
                if !turn.pinyin.isEmpty { lines.append("PINYIN: \(turn.pinyin)") }
                if !turn.english.isEmpty { lines.append("ENGLISH: \(turn.english)") }
                return lines.joined(separator: "\n")
            case .intermediate:
                var lines = ["HANZI: \(turn.hanzi)"]
                if !turn.pinyin.isEmpty { lines.append("PINYIN: \(turn.pinyin)") }
                return lines.joined(separator: "\n")
            case .advanced:
                return turn.hanzi
            }
        }
    }

    private static func formatWord(_ word: PromptKnownWord) -> String {
        if word.pinyin.isEmpty {
            return word.hanzi
        }
        return "\(word.hanzi) \(word.pinyin)"
    }

    private static func maxHistoryTurns(for model: ModelChoice) -> Int {
        switch model {
        case .qwen0_5B: return 4
        case .qwen1_5B: return 8
        }
    }

    private static func maxKnownWords(for model: ModelChoice) -> Int {
        switch model {
        case .qwen0_5B: return 8
        case .qwen1_5B: return 16
        }
    }

    private static func maxMistakes(for model: ModelChoice) -> Int {
        switch model {
        case .qwen0_5B: return 3
        case .qwen1_5B: return 6
        }
    }
}
