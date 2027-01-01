import Testing
@testable import Laoshi

struct LevelAdjusterTests {
    private let adjuster = LevelAdjuster()

    @Test func staysPutUntilThereAreEnoughSamples() {
        let recent = Array(repeating: true, count: 5)
        let next = adjuster.adjustedLevel(
            current: .beginner,
            recent: recent,
            turnsSinceChange: 10
        )
        #expect(next == .beginner)
    }

    @Test func promotesAfterHighAccuracy() {
        let recent = [true, true, true, true, true, true, true, false]
        let next = adjuster.adjustedLevel(
            current: .beginner,
            recent: recent,
            turnsSinceChange: 8
        )
        #expect(next == .intermediate)
    }

    @Test func promotesIntermediateToAdvanced() {
        let recent = Array(repeating: true, count: 8)
        let next = adjuster.adjustedLevel(
            current: .intermediate,
            recent: recent,
            turnsSinceChange: 8
        )
        #expect(next == .advanced)
    }

    @Test func doesNotPromotePastAdvanced() {
        let recent = Array(repeating: true, count: 8)
        let next = adjuster.adjustedLevel(
            current: .advanced,
            recent: recent,
            turnsSinceChange: 8
        )
        #expect(next == .advanced)
    }

    @Test func demotesAfterLowAccuracy() {
        let recent = [false, false, false, false, false, true, true, false]
        let next = adjuster.adjustedLevel(
            current: .intermediate,
            recent: recent,
            turnsSinceChange: 8
        )
        #expect(next == .beginner)
    }

    @Test func doesNotDemoteBelowBeginner() {
        let recent = Array(repeating: false, count: 8)
        let next = adjuster.adjustedLevel(
            current: .beginner,
            recent: recent,
            turnsSinceChange: 8
        )
        #expect(next == .beginner)
    }

    @Test func middleAccuracyDoesNotMoveTheLevel() {
        let recent = [true, true, true, false, false, true, false, true]
        let next = adjuster.adjustedLevel(
            current: .intermediate,
            recent: recent,
            turnsSinceChange: 8
        )
        #expect(adjuster.accuracy(of: recent) > 0.40)
        #expect(adjuster.accuracy(of: recent) < 0.85)
        #expect(next == .intermediate)
    }

    @Test func cooldownStopsTheLevelFromFlapping() {
        let recent = Array(repeating: true, count: 8)
        let next = adjuster.adjustedLevel(
            current: .beginner,
            recent: recent,
            turnsSinceChange: 2
        )
        #expect(next == .beginner)
    }

    @Test func hysteresisBandIsWiderThanASingleTurn() {
        #expect(adjuster.promoteAccuracy > adjuster.demoteAccuracy)
        #expect(adjuster.promoteAccuracy - adjuster.demoteAccuracy >= 0.4)
        #expect(adjuster.cooldownTurns >= 4)
        #expect(adjuster.minSamples >= 6)
    }

    @Test func usesOnlyTheRecentWindow() {
        let recent = Array(repeating: false, count: 8) + Array(repeating: true, count: 8)
        let next = adjuster.adjustedLevel(
            current: .beginner,
            recent: recent,
            turnsSinceChange: 8
        )
        #expect(next == .intermediate)
    }
}
