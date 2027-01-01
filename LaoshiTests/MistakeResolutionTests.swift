import Foundation
import SwiftData
import Testing
@testable import Laoshi

struct MistakeResolutionTests {
    @Test func linksRelatedHanziAndPattern() throws {
        let context = try makeContext()
        try CorrectionLogger.record(
            LearnerTurnScore(learnerText: "我是饿", correction: "我饿了"),
            in: context
        )

        let mistakes = try context.fetch(FetchDescriptor<Mistake>())
        #expect(mistakes.count == 1)
        #expect(mistakes.first?.pattern == "shi-with-adjective")
        #expect(mistakes.first?.relatedHanzi.contains("我饿了") == true)
        #expect(mistakes.first?.repeatCount == 1)
        #expect(mistakes.first?.resolved == false)
    }

    @Test func repeatingTheSameMistakeRaisesTheCount() throws {
        let context = try makeContext()
        let score = LearnerTurnScore(learnerText: "我是好", correction: "我很好")
        try CorrectionLogger.record(score, in: context)
        try CorrectionLogger.record(score, in: context)

        let mistakes = try context.fetch(FetchDescriptor<Mistake>())
        #expect(mistakes.count == 1)
        #expect(mistakes.first?.repeatCount == 2)
        #expect(mistakes.first?.resolved == false)
    }

    @Test func correctReuseResolvesTheMistake() throws {
        let context = try makeContext()
        try CorrectionLogger.record(
            LearnerTurnScore(learnerText: "我是饿", correction: "我饿了"),
            in: context
        )
        try CorrectionLogger.record(
            LearnerTurnScore(
                learnerText: "我饿了",
                words: [WordAttempt(hanzi: "饿", pinyin: "è", english: "hungry", correct: true)]
            ),
            in: context
        )

        let mistakes = try context.fetch(FetchDescriptor<Mistake>())
        #expect(mistakes.count == 1)
        #expect(mistakes.first?.resolved == true)
        #expect(mistakes.first?.resolvedAt != nil)
    }

    @Test func unrelatedTurnLeavesTheMistakeOpen() throws {
        let context = try makeContext()
        try CorrectionLogger.record(
            LearnerTurnScore(learnerText: "我是饿", correction: "我饿了"),
            in: context
        )
        try CorrectionLogger.record(
            LearnerTurnScore(learnerText: "你好"),
            in: context
        )

        let mistakes = try context.fetch(FetchDescriptor<Mistake>())
        #expect(mistakes.first?.resolved == false)
    }

    private func makeContext() throws -> ModelContext {
        let container = try LaoshiStore.makeContainer(inMemory: true)
        return ModelContext(container)
    }
}
