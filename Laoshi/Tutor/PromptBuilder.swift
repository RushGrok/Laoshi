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
    /// Compact teaching-plan line from `TeachingPlan.practiceHint`. Empty skips it.
    var practiceHint: String
    /// Hot or Low Power Mode: ask for a shorter reply instead of chopping mid-tag.
    var shortReply: Bool

    init(
        level: LearnerLevel = .default,
        model: ModelChoice = .default,
        knownWords: [PromptKnownWord] = [],
        mistakes: [PromptMistake] = [],
        history: [PromptTurn] = [],
        learnerUtterance: String,
        practiceHint: String = "",
        shortReply: Bool = false
    ) {
        self.level = level
        self.model = model
        self.knownWords = knownWords
        self.mistakes = mistakes
        self.history = history
        self.learnerUtterance = learnerUtterance
        self.practiceHint = practiceHint
        self.shortReply = shortReply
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
    /// Few-shot correction demo kept in the prompt. Nil when the level skips it.
    var fewShotLearner: String?
    var fewShotFix: String?
}

/// Fixed correction demo. The pair never copies a logged learner mistake.
struct CorrectionFewShot: Sendable, Equatable {
    var learner: String
    var hanzi: String
    var english: String
    var fix: String
    var note: String

    var assistant: String {
        [
            "HANZI: \(hanzi)",
            "ENGLISH: \(english)",
            "FIX: \(fix)",
            "NOTE: \(note)"
        ].joined(separator: "\n")
    }

    static let primary = CorrectionFewShot(
        learner: "我是饿",
        hanzi: "你饿了吗？",
        english: "Are you hungry?",
        fix: "我饿了",
        note: "Use 了, not 是, with adjectives like 饿."
    )

    static let fallback = CorrectionFewShot(
        learner: "我是忙",
        hanzi: "你忙吗？",
        english: "Are you busy?",
        fix: "我很忙",
        note: "Use 很, not 是, with adjectives like 忙."
    )

    static func chosen(avoiding mistakes: [PromptMistake]) -> CorrectionFewShot {
        if overlapsMistakes(primary, mistakes: mistakes) {
            return fallback
        }
        return primary
    }

    static func overlapsMistakes(_ example: CorrectionFewShot, mistakes: [PromptMistake]) -> Bool {
        mistakes.contains { mistake in
            matches(mistake.text, example.learner)
                || matches(mistake.correction, example.learner)
                || matches(mistake.text, example.fix)
                || matches(mistake.correction, example.fix)
        }
    }

    private static func matches(_ logged: String, _ example: String) -> Bool {
        let left = logged.trimmingCharacters(in: .whitespacesAndNewlines)
        let right = example.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !left.isEmpty, !right.isEmpty else { return false }
        return left == right || left.contains(right) || right.contains(left)
    }
}

/// Builds compact tutor prompts for Qwen2.5-Instruct 0.5B and 1.5B.
enum PromptBuilder {
    static func tokenBudget(for model: ModelChoice) -> Int {
        PromptBudget.tokens(for: model)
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
            // Few-shot is fixed cost. Trim history and known words before mistakes.
            if !history.isEmpty {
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
            mistakes: mistakes,
            practiceHint: context.practiceHint,
            shortReply: context.shortReply
        )
        let user = userPrompt(
            utterance: context.learnerUtterance,
            level: context.level,
            shortReply: context.shortReply
        )
        let fewShot = usesFewShot(context.level) ? CorrectionFewShot.chosen(avoiding: mistakes) : nil

        var turns: [(role: String, content: String)] = []
        if let fewShot {
            turns.append((role: "user", content: fewShot.learner))
            turns.append((role: "assistant", content: fewShot.assistant))
        }
        turns.append(contentsOf: history.map { turn in
            (role: turn.speaker == .learner ? "user" : "assistant",
             content: historyContent(for: turn, level: context.level, shortReply: context.shortReply))
        })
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
            keptMistakes: mistakes.count,
            fewShotLearner: fewShot?.learner,
            fewShotFix: fewShot?.fix
        )
    }

    private static func usesFewShot(_ level: LearnerLevel) -> Bool {
        switch level {
        case .beginner, .intermediate:
            return true
        case .advanced:
            return false
        }
    }

    static func systemPrompt(
        level: LearnerLevel,
        words: [PromptKnownWord],
        mistakes: [PromptMistake],
        practiceHint: String = "",
        shortReply: Bool = false
    ) -> String {
        // Stable instructions first so consecutive turns share a long token prefix.
        // Level, memory, and the teaching plan change more often, so they come last.
        var lines: [String] = [
            "You are Laoshi, a kind Mandarin tutor."
        ]
        lines.append(contentsOf: scaffoldingLines(for: level, shortReply: shortReply))
        lines.append("If the learner errs: show the correct form, explain in one short line, ask them to try again.")
        lines.append("Never shame the learner.")
        lines.append("Level: \(level.rawValue).")

        if !words.isEmpty {
            let listed = words.map(formatWord).joined(separator: "; ")
            lines.append("Known words: \(listed)")
        }
        if !mistakes.isEmpty {
            let listed = mistakes.map { "\($0.text) -> \($0.correction)" }.joined(separator: "; ")
            lines.append("Recent mistakes: \(listed)")
        }
        let hint = practiceHint.trimmingCharacters(in: .whitespacesAndNewlines)
        if !hint.isEmpty {
            lines.append(hint)
        }
        return lines.joined(separator: "\n")
    }

    static func userPrompt(utterance: String, level: LearnerLevel, shortReply: Bool = false) -> String {
        let said = utterance.trimmingCharacters(in: .whitespacesAndNewlines)
        let limit = shortReply
            ? " Keep the whole reply short enough to finish every tag."
            : ""
        switch level {
        case .beginner:
            return "Learner: \(said)\nReply with HANZI and ENGLISH lines. If they erred, add FIX.\(limit)"
        case .intermediate:
            return "Learner: \(said)\nReply with a HANZI line. If they erred, add FIX.\(limit)"
        case .advanced:
            return "Learner: \(said)\nReply with a HANZI line.\(limit)"
        }
    }

    private static func scaffoldingLines(for level: LearnerLevel, shortReply: Bool) -> [String] {
        switch level {
        case .beginner:
            return [
                "Use short phrases. Teach tones first. Speak slowly.",
                "Always reply in exactly this format:",
                "HANZI: <characters>",
                "ENGLISH: <English>",
                "If the learner errs, also write:",
                "FIX: <correct Chinese>",
                "NOTE: <one short line>",
                shortReply
                    ? "Keep HANZI to one short sentence. Finish every tag. Do not stop mid-word."
                    : "Keep HANZI to one or two short sentences."
            ]
        case .intermediate:
            return [
                "Use short sentences. English scaffolding comes off.",
                "Reply in this format:",
                "HANZI: <characters>",
                "Add ENGLISH only if the learner is stuck.",
                "If the learner errs, also write:",
                "FIX: <correct Chinese>",
                "NOTE: <one short line>",
                shortReply
                    ? "Keep HANZI to one short sentence. Finish every tag. Do not stop mid-word."
                    : "Keep HANZI to two short sentences."
            ]
        case .advanced:
            return [
                shortReply ? "Use short, natural Chinese." : "Use longer, natural Chinese.",
                "Reply in this format:",
                "HANZI: <characters>",
                "Skip ENGLISH unless the learner asks.",
                "If the learner errs, add FIX: <correct Chinese>.",
                shortReply ? "Finish every tag. Do not stop mid-word." : ""
            ].filter { !$0.isEmpty }
        }
    }

    private static func historyContent(for turn: PromptTurn, level: LearnerLevel, shortReply: Bool) -> String {
        switch turn.speaker {
        case .learner:
            // Match the current-turn user block so the next prompt shares that prefix.
            return userPrompt(utterance: turn.hanzi, level: level, shortReply: shortReply)
        case .laoshi:
            switch level {
            case .beginner:
                var lines = ["HANZI: \(turn.hanzi)"]
                if !turn.english.isEmpty { lines.append("ENGLISH: \(turn.english)") }
                return lines.joined(separator: "\n")
            case .intermediate:
                return "HANZI: \(turn.hanzi)"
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
