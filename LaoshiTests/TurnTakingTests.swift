import Foundation
import Testing
@testable import Laoshi

struct TurnTakingTests {
    @Test func silenceAfterPartialEndsTheUtterance() {
        var turn = TurnTaking(silenceTimeout: .milliseconds(800))
        let start = ContinuousClock.now

        #expect(turn.apply(.partial("你好"), now: start) == nil)
        #expect(turn.tick(now: start.advanced(by: .milliseconds(400))) == nil)
        #expect(turn.tick(now: start.advanced(by: .milliseconds(800))) == "你好")
        #expect(turn.currentText.isEmpty)
    }

    @Test func recognizerFinalStillWaitsForSilence() {
        var turn = TurnTaking(silenceTimeout: .milliseconds(500))
        let start = ContinuousClock.now

        #expect(turn.apply(.finalized("我想喝茶"), now: start) == nil)
        #expect(turn.currentText == "我想喝茶")
        #expect(turn.tick(now: start.advanced(by: .milliseconds(500))) == "我想喝茶")
    }

    @Test func continuedSpeechResetsTheSilenceTimer() {
        var turn = TurnTaking(silenceTimeout: .milliseconds(700))
        let start = ContinuousClock.now

        _ = turn.apply(.partial("how do I say"), now: start)
        _ = turn.apply(.partial("how do I say 你好"), now: start.advanced(by: .milliseconds(400)))
        #expect(turn.tick(now: start.advanced(by: .milliseconds(900))) == nil)
        #expect(turn.tick(now: start.advanced(by: .milliseconds(1100))) == "how do I say 你好")
    }

    @Test func restartKeepsCommittedTextWithoutAGap() {
        var turn = TurnTaking(silenceTimeout: .milliseconds(600))
        let start = ContinuousClock.now

        _ = turn.apply(.finalized("今天"), now: start)
        _ = turn.apply(.partial("天气很好"), now: start.advanced(by: .milliseconds(100)))
        _ = turn.apply(.restarted, now: start.advanced(by: .milliseconds(120)))
        #expect(turn.currentText == "今天天气很好")
        #expect(turn.tick(now: start.advanced(by: .milliseconds(800))) == "今天天气很好")
    }

    @Test func emptySilenceDoesNotEmit() {
        var turn = TurnTaking(silenceTimeout: .milliseconds(200))
        #expect(turn.tick(now: .now) == nil)
        #expect(turn.apply(.partial("   ")) == nil)
        #expect(turn.tick(now: ContinuousClock.now.advanced(by: .seconds(2))) == nil)
    }
}
