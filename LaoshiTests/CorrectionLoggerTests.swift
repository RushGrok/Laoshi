import Foundation
import SwiftData
import Testing
@testable import Laoshi

struct CorrectionLoggerTests {
    @Test func logsAMistakeWhenTheLearnerErrs() throws {
        let context = try makeContext()
        let score = LearnerTurnScore(
            learnerText: "我是好",
            correction: "我很好",
            words: [WordAttempt(hanzi: "我", pinyin: "wǒ", english: "I", correct: true)]
        )

        try CorrectionLogger.record(score, in: context)

        let mistakes = try context.fetch(FetchDescriptor<Mistake>())
        #expect(mistakes.count == 1)
        #expect(mistakes.first?.text == "我是好")
        #expect(mistakes.first?.correction == "我很好")
    }

    @Test func doesNotLogAMistakeWhenTheFormIsAlreadyCorrect() throws {
        let context = try makeContext()
        try CorrectionLogger.record(
            LearnerTurnScore(learnerText: "我很好", correction: "我很好"),
            in: context
        )

        let mistakes = try context.fetch(FetchDescriptor<Mistake>())
        #expect(mistakes.isEmpty)
    }

    @Test func correctWordsCreateAndThenUpdateKnownWord() throws {
        let context = try makeContext()
        let word = WordAttempt(hanzi: "你好", pinyin: "nǐ hǎo", english: "hello", correct: true)

        try CorrectionLogger.record(
            LearnerTurnScore(learnerText: "你好", words: [word]),
            in: context
        )
        try CorrectionLogger.record(
            LearnerTurnScore(learnerText: "你好", words: [word]),
            in: context
        )

        let words = try context.fetch(FetchDescriptor<KnownWord>())
        #expect(words.count == 1)
        #expect(words.first?.hanzi == "你好")
        #expect(words.first?.timesSeen == 2)
        #expect(words.first?.timesCorrect == 2)
    }

    @Test func incorrectWordIncrementsSeenWithoutRaisingCorrect() throws {
        let context = try makeContext()
        try CorrectionLogger.recordWord(
            WordAttempt(hanzi: "好", pinyin: "hǎo", english: "good", correct: false),
            in: context
        )
        try context.save()

        let words = try context.fetch(FetchDescriptor<KnownWord>())
        #expect(words.count == 1)
        #expect(words.first?.timesSeen == 1)
        #expect(words.first?.timesCorrect == 0)
    }

    @Test func scoreFromParsedReplyUsesTheFixLine() {
        let reply = TutorReply(
            hanzi: "我们说：我很好。请再说一次。",
            pinyin: "Wǒmen shuō: wǒ hěn hǎo.",
            english: "We say: I'm fine.",
            correction: "我很好",
            note: "Use 很 before 好."
        )
        let score = CorrectionLogger.score(learnerText: "我是好", reply: reply)
        #expect(!score.wasCorrect)
        #expect(score.correction == "我很好")
    }

    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: KnownWord.self, Mistake.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        return ModelContext(container)
    }
}
