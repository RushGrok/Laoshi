import Foundation
import SwiftData
import Testing
@testable import Laoshi

struct TeachingPlanTests {
    @Test func picksDueWordsAndSkipsFutureOnes() throws {
        let context = try makeContext()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        context.insert(
            KnownWord(
                hanzi: "饿",
                pinyin: "è",
                english: "hungry",
                timesSeen: 2,
                dueDate: now.addingTimeInterval(-60)
            )
        )
        context.insert(
            KnownWord(
                hanzi: "忙",
                pinyin: "máng",
                english: "busy",
                timesSeen: 2,
                dueDate: now.addingTimeInterval(86_400)
            )
        )
        try context.save()

        let plan = try TeachingPlanProvider.plan(in: context, model: .qwen0_5B, now: now)
        #expect(plan.dueWords.map(\.hanzi) == ["饿"])
        #expect(plan.practiceHint.contains("饿"))
        #expect(plan.practiceHint.contains("hungry"))
        #expect(!plan.practiceHint.contains("忙"))
    }

    @Test func prefersRepeatedUnresolvedMistakes() throws {
        let context = try makeContext()
        context.insert(Mistake(text: "我是好", correction: "我很好", repeatCount: 1, resolved: false))
        context.insert(Mistake(text: "我是饿", correction: "我饿了", repeatCount: 4, resolved: false))
        context.insert(Mistake(text: "你好吗", correction: "你好", repeatCount: 9, resolved: true))
        try context.save()

        let plan = try TeachingPlanProvider.plan(in: context, model: .qwen0_5B)
        #expect(plan.mistakes.count == 1)
        #expect(plan.mistakes.first?.text == "我是饿")
        #expect(plan.practiceHint.contains("我是饿 -> 我饿了"))
        #expect(plan.promptMistakes.first?.correction == "我饿了")
    }

    @Test func halfBillionPlanStaysSmall() throws {
        let context = try makeContext()
        let now = Date()
        for index in 0..<6 {
            context.insert(
                KnownWord(
                    hanzi: "词\(index)",
                    pinyin: "cí",
                    english: "word",
                    timesSeen: 1,
                    dueDate: now.addingTimeInterval(-10)
                )
            )
        }
        try context.save()

        let small = try TeachingPlanProvider.plan(in: context, model: .qwen0_5B, now: now)
        let large = try TeachingPlanProvider.plan(in: context, model: .qwen1_5B, now: now)
        #expect(small.dueWords.count == 2)
        #expect(large.dueWords.count == 3)
        #expect(small.practiceHint.count < 160)
    }

    private func makeContext() throws -> ModelContext {
        let container = try LaoshiStore.makeContainer(inMemory: true)
        return ModelContext(container)
    }
}
