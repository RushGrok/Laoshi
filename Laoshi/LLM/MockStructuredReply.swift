import Foundation

extension MockLLMService {
    /// Structured canned reply for tutor-brain tests and the simulator UI.
    /// The mock emits HANZI / ENGLISH / FIX, matching the prompt format.
    /// Pinyin is generated later by `TutorReplyPostProcessor`.
    /// `generate(prompt:)` streams this structured text.

    static func level(in prompt: String) -> LearnerLevel {
        if prompt.contains("Level: intermediate") { return .intermediate }
        if prompt.contains("Level: advanced") { return .advanced }
        return .beginner
    }
    static func structuredReply(
        for prompt: String,
        level: LearnerLevel = .beginner
    ) -> String {
        TutorReplyFormat.render(structuredTutorReply(for: prompt, level: level), level: level)
    }

    static func structuredTutorReply(
        for prompt: String,
        level: LearnerLevel = .beginner
    ) -> TutorReply {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let learnerLine = learnerUtterance(in: trimmed)

        if looksLikeMistake(learnerLine) {
            return correctionReply(level: level)
        }
        if learnerLine.contains("你好")
            || cannedContainsWholeWord(learnerLine, "hello")
            || cannedContainsWholeWord(learnerLine, "hi")
        {
            return greetingReply(level: level)
        }
        if learnerLine.contains("谢谢")
            || cannedContainsWholeWord(learnerLine, "thank")
            || cannedContainsWholeWord(learnerLine, "thanks")
        {
            return thanksReply(level: level)
        }
        if learnerLine.isEmpty {
            return emptyReply(level: level)
        }
        return continueReply(level: level)
    }

    private static func learnerUtterance(in prompt: String) -> String {
        if let range = prompt.range(of: "Learner:", options: .backwards) {
            let after = prompt[range.upperBound...]
            let line = after.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).first
            return String(line ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return prompt
    }

    private static func looksLikeMistake(_ text: String) -> Bool {
        text.contains("我是好") || text.contains("我很好吗") || text.contains("wo hen hao")
    }

    private static func greetingReply(level: LearnerLevel) -> TutorReply {
        switch level {
        case .beginner:
            return TutorReply(
                hanzi: "你好！我是你的中文老师。今天我们慢慢说，好吗？",
                pinyin: "Nǐ hǎo! Wǒ shì nǐ de Zhōngwén lǎoshī. Jīntiān wǒmen màn man shuō, hǎo ma?",
                english: "Hi! I'm your Chinese teacher. Let's speak slowly today, OK?"
            )
        case .intermediate:
            return TutorReply(
                hanzi: "你好！今天我们慢慢说，好吗？",
                pinyin: "Nǐ hǎo! Jīntiān wǒmen màn man shuō, hǎo ma?"
            )
        case .advanced:
            return TutorReply(hanzi: "你好！今天想聊什么？")
        }
    }

    private static func thanksReply(level: LearnerLevel) -> TutorReply {
        switch level {
        case .beginner:
            return TutorReply(
                hanzi: "很好！请再说一次，好吗？",
                pinyin: "Hěn hǎo! Qǐng zài shuō yí cì, hǎo ma?",
                english: "Very good! Please say it again, OK?"
            )
        case .intermediate:
            return TutorReply(
                hanzi: "很好！请再说一次。",
                pinyin: "Hěn hǎo! Qǐng zài shuō yí cì."
            )
        case .advanced:
            return TutorReply(hanzi: "不错，我们继续。")
        }
    }

    private static func emptyReply(level: LearnerLevel) -> TutorReply {
        switch level {
        case .beginner:
            return TutorReply(
                hanzi: "没关系，慢慢来。请跟我读：你好。",
                pinyin: "Méi guānxi, màn man lái. Qǐng gēn wǒ dú: nǐ hǎo.",
                english: "It's OK, take it slowly. Please read after me: hello."
            )
        case .intermediate:
            return TutorReply(
                hanzi: "没关系，请跟我读：你好。",
                pinyin: "Méi guānxi, qǐng gēn wǒ dú: nǐ hǎo."
            )
        case .advanced:
            return TutorReply(hanzi: "没关系，你想说什么？")
        }
    }

    private static func continueReply(level: LearnerLevel) -> TutorReply {
        switch level {
        case .beginner:
            return TutorReply(
                hanzi: "我听懂了。我们继续练习吧。你想说什么？",
                pinyin: "Wǒ tīng dǒng le. Wǒmen jìxù liànxí ba. Nǐ xiǎng shuō shénme?",
                english: "I understood. Let's keep practicing. What do you want to say?"
            )
        case .intermediate:
            return TutorReply(
                hanzi: "我听懂了。你想说什么？",
                pinyin: "Wǒ tīng dǒng le. Nǐ xiǎng shuō shénme?"
            )
        case .advanced:
            return TutorReply(hanzi: "我听懂了。接着说吧。")
        }
    }

    private static func correctionReply(level: LearnerLevel) -> TutorReply {
        switch level {
        case .beginner:
            return TutorReply(
                hanzi: "我们说：我很好。请再说一次。",
                pinyin: "Wǒmen shuō: wǒ hěn hǎo. Qǐng zài shuō yí cì.",
                english: "We say: I'm fine. Please say it again.",
                correction: "我很好",
                note: "Use 很 before 好, not 是."
            )
        case .intermediate:
            return TutorReply(
                hanzi: "应该说：我很好。请再说一次。",
                pinyin: "Yīnggāi shuō: wǒ hěn hǎo. Qǐng zài shuō yí cì.",
                correction: "我很好",
                note: "很, not 是."
            )
        case .advanced:
            return TutorReply(
                hanzi: "这里用「我很好」，请再试一次。",
                correction: "我很好",
                note: "形容词前用很。"
            )
        }
    }

    /// Local whole-word check so this extension does not depend on sprint 4 helpers.
    private static func cannedContainsWholeWord(_ text: String, _ word: String) -> Bool {
        let pattern = "\\b\(NSRegularExpression.escapedPattern(for: word))\\b"
        return text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
}
