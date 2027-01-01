import Testing
@testable import Laoshi

struct PromptBuilderTests {
    @Test func qwenTemplateWrapsSystemUserAndAssistant() {
        let built = PromptBuilder.build(
            PromptContext(level: .beginner, model: .qwen1_5B, learnerUtterance: "你好")
        )

        #expect(built.rendered.contains("<|im_start|>system\n"))
        #expect(built.rendered.contains("<|im_end|>"))
        #expect(built.rendered.contains("<|im_start|>user\n"))
        #expect(built.rendered.contains("<|im_start|>assistant\n"))
        #expect(built.rendered.hasSuffix("<|im_start|>assistant\n"))
        #expect(built.system.contains("Level: beginner."))
        #expect(built.user.contains("你好"))
    }

    @Test func beginnerPromptKeepsEnglishAndToneFirstTeaching() {
        let built = PromptBuilder.build(
            PromptContext(level: .beginner, model: .qwen0_5B, learnerUtterance: "我很好")
        )

        #expect(built.system.contains("Teach tones first"))
        #expect(built.system.contains("HANZI:"))
        #expect(built.system.contains("ENGLISH:"))
        #expect(built.system.contains("FIX: <correct Chinese>"))
        #expect(built.system.contains("NOTE: <one short line>"))
        #expect(!built.system.contains("FIX: 我很好"))
        #expect(built.fewShotLearner == "我是饿")
        #expect(built.fewShotFix == "我饿了")
        #expect(built.rendered.contains("<|im_start|>user\n我是饿<|im_end|>"))
        #expect(built.rendered.contains("FIX: 我饿了"))
        #expect(!built.system.contains("PINYIN:"))
        #expect(built.system.contains("short phrases"))
        #expect(built.user.contains("HANZI and ENGLISH"))
        #expect(!built.user.contains("PINYIN"))
    }

    @Test func intermediatePromptDropsEnglishScaffolding() {
        let built = PromptBuilder.build(
            PromptContext(level: .intermediate, model: .qwen1_5B, learnerUtterance: "今天天气很好")
        )

        #expect(built.system.contains("Level: intermediate."))
        #expect(built.system.contains("English scaffolding comes off"))
        #expect(!built.system.contains("PINYIN:"))
        #expect(!built.system.contains("ENGLISH: <English>"))
        #expect(built.system.contains("FIX: <correct Chinese>"))
        #expect(built.system.contains("NOTE: <one short line>"))
        #expect(built.user.contains("HANZI line"))
        #expect(!built.user.contains("PINYIN"))
    }

    @Test func advancedPromptAsksForNaturalChinese() {
        let built = PromptBuilder.build(
            PromptContext(level: .advanced, model: .qwen1_5B, learnerUtterance: "最近工作忙吗")
        )

        #expect(built.system.contains("Level: advanced."))
        #expect(built.system.contains("natural Chinese"))
        #expect(!built.system.contains("PINYIN:"))
        #expect(built.user.contains("HANZI line"))
        #expect(!built.user.contains("PINYIN"))
    }

    @Test func promptsDoNotAskTheModelForPinyin() {
        for level in LearnerLevel.allCases {
            let built = PromptBuilder.build(
                PromptContext(level: level, model: .qwen0_5B, learnerUtterance: "你好")
            )
            #expect(!built.system.contains("PINYIN:"))
            #expect(!built.user.contains("PINYIN"))
        }
    }

    @Test func halfBillionBudgetIsSmallerThanOnePointFive() {
        #expect(PromptBudget.qwen0_5B < PromptBudget.qwen1_5B)
        #expect(PromptBuilder.tokenBudget(for: .qwen0_5B) == PromptBudget.qwen0_5B)
        #expect(PromptBuilder.tokenBudget(for: .qwen1_5B) == PromptBudget.qwen1_5B)
        #expect(PromptBudget.qwen0_5B == 640)
        #expect(PromptBudget.qwen1_5B == 768)
    }

    @Test func builtPromptsStayInsideTheModelBudget() {
        let context = crowdedContext(model: .qwen0_5B)
        let small = PromptBuilder.build(context)
        #expect(small.estimatedTokens <= small.tokenBudget)

        var largeContext = context
        largeContext.model = .qwen1_5B
        let large = PromptBuilder.build(largeContext)
        #expect(large.estimatedTokens <= large.tokenBudget)
        #expect(small.tokenBudget < large.tokenBudget)
    }

    @Test func overBudgetTrimsOldestHistoryThenWordsThenMistakes() {
        let built = PromptBuilder.build(crowdedContext(model: .qwen0_5B))

        #expect(built.keptHistoryTurns < 12)
        #expect(built.keptHistoryTurns <= 4)
        #expect(!built.rendered.contains("历史句子0"))
        #expect(built.rendered.contains("当前这句"))
        #expect(built.estimatedTokens <= PromptBudget.qwen0_5B)
    }

    @Test func halfBillionKeepsFewerContextItemsThanOnePointFive() {
        let small = PromptBuilder.build(crowdedContext(model: .qwen0_5B))
        let large = PromptBuilder.build(crowdedContext(model: .qwen1_5B))

        #expect(small.keptHistoryTurns <= large.keptHistoryTurns)
        #expect(small.keptKnownWords <= large.keptKnownWords)
        #expect(small.keptMistakes <= large.keptMistakes)
        #expect(small.estimatedTokens <= large.estimatedTokens || small.tokenBudget < large.tokenBudget)
    }

    @Test func historyRendersLaoshiTurnsWithLevelScaffolding() {
        let history = [
            PromptTurn(speaker: .learner, hanzi: "你好"),
            PromptTurn(
                speaker: .laoshi,
                hanzi: "你好！",
                pinyin: "Nǐ hǎo!",
                english: "Hi!"
            )
        ]

        let beginner = PromptBuilder.build(
            PromptContext(
                level: .beginner,
                model: .qwen1_5B,
                history: history,
                learnerUtterance: "我很好"
            )
        )
        #expect(!beginner.rendered.contains("PINYIN:"))
        #expect(beginner.rendered.contains("ENGLISH: Hi!"))
        #expect(beginner.rendered.contains("HANZI: 你好！"))

        let advanced = PromptBuilder.build(
            PromptContext(
                level: .advanced,
                model: .qwen1_5B,
                history: history,
                learnerUtterance: "我很好"
            )
        )
        #expect(advanced.rendered.contains("<|im_start|>assistant\n你好！<|im_end|>"))
        #expect(!advanced.rendered.contains("ENGLISH: Hi!"))
    }

    @Test func knownWordsAndMistakesAppearInTheSystemPrompt() {
        let built = PromptBuilder.build(
            PromptContext(
                level: .beginner,
                model: .qwen1_5B,
                knownWords: [PromptKnownWord(hanzi: "你好", pinyin: "nǐ hǎo", english: "hello")],
                mistakes: [PromptMistake(text: "我是好", correction: "我很好")],
                learnerUtterance: "谢谢"
            )
        )

        #expect(built.system.contains("Known words: 你好 nǐ hǎo"))
        #expect(built.system.contains("Recent mistakes: 我是好 -> 我很好"))
        #expect(built.system.contains("ask them to try again"))
    }

    @Test func practiceHintFromTheTeachingPlanAppearsInTheSystemPrompt() {
        let built = PromptBuilder.build(
            PromptContext(
                level: .beginner,
                model: .qwen0_5B,
                learnerUtterance: "你好",
                practiceHint: "Practice: Ask the learner to use 饿 (hungry) in a sentence."
            )
        )
        #expect(built.system.contains("Practice: Ask the learner to use 饿 (hungry) in a sentence."))
        #expect(built.estimatedTokens <= PromptBudget.qwen0_5B)
    }

    @Test func fewShotNeverCopiesALoggedMistake() {
        let mistakes = [
            PromptMistake(text: "我是好", correction: "我很好"),
            PromptMistake(text: "谢谢你", correction: "谢谢")
        ]
        let built = PromptBuilder.build(
            PromptContext(
                level: .beginner,
                model: .qwen0_5B,
                mistakes: mistakes,
                learnerUtterance: "你好"
            )
        )

        #expect(built.fewShotLearner == CorrectionFewShot.primary.learner)
        #expect(built.fewShotFix == CorrectionFewShot.primary.fix)
        assertFewShotAvoidsMistakes(built, mistakes: mistakes)
    }

    @Test func fewShotFallsBackWhenPrimaryExampleIsALoggedMistake() {
        let mistakes = [
            PromptMistake(text: "我是饿", correction: "我饿了"),
            PromptMistake(text: "我是好", correction: "我很好")
        ]
        let built = PromptBuilder.build(
            PromptContext(
                level: .beginner,
                model: .qwen0_5B,
                mistakes: mistakes,
                learnerUtterance: "你好"
            )
        )

        #expect(built.fewShotLearner == CorrectionFewShot.fallback.learner)
        #expect(built.fewShotFix == CorrectionFewShot.fallback.fix)
        #expect(built.rendered.contains("我是忙"))
        #expect(built.rendered.contains("FIX: 我很忙"))
        #expect(!built.rendered.contains("<|im_start|>user\n我是饿<|im_end|>"))
        assertFewShotAvoidsMistakes(built, mistakes: mistakes)
    }

    @Test func fewShotFallsBackWhenPrimaryFixAppearsAsACorrection() {
        let mistakes = [PromptMistake(text: "我饿", correction: "我饿了")]
        let built = PromptBuilder.build(
            PromptContext(
                level: .intermediate,
                model: .qwen1_5B,
                mistakes: mistakes,
                learnerUtterance: "你好"
            )
        )

        #expect(built.fewShotLearner == CorrectionFewShot.fallback.learner)
        #expect(built.fewShotFix == CorrectionFewShot.fallback.fix)
        assertFewShotAvoidsMistakes(built, mistakes: mistakes)
    }

    @Test func halfBillionKeepsFewShotWhenTrimmingHistoryAndWords() {
        let built = PromptBuilder.build(crowdedContext(model: .qwen0_5B))
        #expect(built.fewShotLearner == CorrectionFewShot.primary.learner)
        #expect(built.rendered.contains("FIX: 我饿了"))
        #expect(built.estimatedTokens <= PromptBudget.qwen0_5B)
        #expect(built.keptHistoryTurns < 12)
    }

    @Test func consecutiveTurnsShareALongStablePrefix() {
        let first = PromptBuilder.build(
            PromptContext(
                level: .beginner,
                model: .qwen1_5B,
                knownWords: [PromptKnownWord(hanzi: "你好", pinyin: "nǐ hǎo", english: "hello")],
                mistakes: [PromptMistake(text: "我是好", correction: "我很好")],
                history: [],
                learnerUtterance: "你好",
                practiceHint: "Practice: Ask the learner to use 饿 (hungry) in a sentence."
            )
        )
        let second = PromptBuilder.build(
            PromptContext(
                level: .beginner,
                model: .qwen1_5B,
                knownWords: [PromptKnownWord(hanzi: "你好", pinyin: "nǐ hǎo", english: "hello")],
                mistakes: [PromptMistake(text: "我是好", correction: "我很好")],
                history: [
                    PromptTurn(speaker: .learner, hanzi: "你好"),
                    PromptTurn(speaker: .laoshi, hanzi: "你好！", english: "Hi!")
                ],
                learnerUtterance: "谢谢",
                practiceHint: "Practice: Ask the learner to use 饿 (hungry) in a sentence."
            )
        )

        let shared = sharedPrefix(first.rendered, second.rendered)
        #expect(shared.contains("You are Laoshi, a kind Mandarin tutor."))
        #expect(shared.contains("Always reply in exactly this format:"))
        #expect(shared.contains("<|im_start|>user\n我是饿<|im_end|>"))
        #expect(shared.contains("Learner: 你好"))
        #expect(TokenEstimator.estimate(shared) >= 80)
        #expect(shared.count > first.rendered.count / 2)
        #expect(first.estimatedTokens <= PromptBudget.qwen1_5B)
        #expect(second.estimatedTokens <= PromptBudget.qwen1_5B)
        #expect(first.system.hasPrefix("You are Laoshi, a kind Mandarin tutor."))
        #expect(first.system.contains("Level: beginner."))
        let levelRange = first.system.range(of: "Level: beginner.")
        let formatRange = first.system.range(of: "Always reply in exactly this format:")
        #expect(levelRange != nil && formatRange != nil)
        if let levelRange, let formatRange {
            #expect(formatRange.lowerBound < levelRange.lowerBound)
        }
    }

    @Test func shortReplyPromptAsksToFinishEveryTag() {
        let built = PromptBuilder.build(
            PromptContext(
                level: .beginner,
                model: .qwen0_5B,
                learnerUtterance: "你好",
                shortReply: true
            )
        )
        #expect(built.system.contains("Finish every tag"))
        #expect(built.user.contains("short enough to finish every tag"))
        #expect(built.estimatedTokens <= PromptBudget.qwen0_5B)
    }

    @Test func tokenEstimatorCountsCjkAndSpecialTokens() {
        #expect(TokenEstimator.estimate("你好") == 2)
        #expect(TokenEstimator.estimate("<|im_start|>") == 1)
        #expect(TokenEstimator.estimate("<|im_end|>") == 1)
        #expect(TokenEstimator.estimate("hello") == 2)
        #expect(TokenEstimator.estimate("") == 0)
    }

    private func sharedPrefix(_ lhs: String, _ rhs: String) -> String {
        var end = lhs.startIndex
        var left = lhs.startIndex
        var right = rhs.startIndex
        while left < lhs.endIndex, right < rhs.endIndex, lhs[left] == rhs[right] {
            left = lhs.index(after: left)
            right = rhs.index(after: right)
            end = left
        }
        return String(lhs[..<end])
    }

    private func assertFewShotAvoidsMistakes(_ built: BuiltPrompt, mistakes: [PromptMistake]) {
        let learner = built.fewShotLearner ?? ""
        let fix = built.fewShotFix ?? ""
        #expect(!learner.isEmpty)
        #expect(!fix.isEmpty)
        for mistake in mistakes {
            #expect(mistake.text != learner)
            #expect(mistake.correction != learner)
            #expect(mistake.text != fix)
            #expect(mistake.correction != fix)
            #expect(!mistake.text.contains(learner))
            #expect(!mistake.correction.contains(learner))
            #expect(!mistake.text.contains(fix))
            #expect(!mistake.correction.contains(fix))
        }
        #expect(!built.system.contains("FIX: \(fix)"))
    }

    private func crowdedContext(model: ModelChoice) -> PromptContext {
        let history = (0..<12).map { index in
            PromptTurn(
                speaker: index.isMultiple(of: 2) ? .learner : .laoshi,
                hanzi: "历史句子\(index)今天我们慢慢说中文好吗",
                pinyin: "Lìshǐ jùzi.",
                english: "History sentence \(index)."
            )
        }
        let words = (0..<20).map { index in
            PromptKnownWord(hanzi: "词\(index)", pinyin: "cí", english: "word \(index)")
        }
        let mistakes = (0..<8).map { index in
            PromptMistake(text: "错\(index)", correction: "对\(index)")
        }
        return PromptContext(
            level: .beginner,
            model: model,
            knownWords: words,
            mistakes: mistakes,
            history: history,
            learnerUtterance: "当前这句"
        )
    }
}
