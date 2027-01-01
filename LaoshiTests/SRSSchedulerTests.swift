import Foundation
import Testing
@testable import Laoshi

struct SRSSchedulerTests {
    private let calendar = Calendar(identifier: .gregorian)
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func firstGoodReviewSchedulesOneDay() {
        let next = SRSScheduler.schedule(SRSCardState(), grade: .good, now: now, calendar: calendar)
        #expect(next.repetitions == 1)
        #expect(next.intervalDays == 1)
        #expect(next.lapses == 0)
        #expect(next.dueDate == calendar.date(byAdding: .day, value: 1, to: now))
        #expect(next.ease == SRSScheduler.updatedEase(SRSScheduler.defaultEase, grade: .good))
    }

    @Test func secondGoodReviewSchedulesSixDays() {
        let first = SRSScheduler.schedule(SRSCardState(), grade: .good, now: now, calendar: calendar)
        let second = SRSScheduler.schedule(first, grade: .good, now: now, calendar: calendar)
        #expect(second.repetitions == 2)
        #expect(second.intervalDays == 6)
    }

    @Test func laterGoodReviewMultipliesByEase() {
        var state = SRSCardState(ease: 2.5, intervalDays: 6, repetitions: 2, lapses: 0, dueDate: now)
        state = SRSScheduler.schedule(state, grade: .good, now: now, calendar: calendar)
        #expect(state.repetitions == 3)
        #expect(state.intervalDays == Int((6.0 * state.ease).rounded()))
        #expect(state.intervalDays >= 6)
    }

    @Test func missResetsRepetitionsAndCountsALapse() {
        let learned = SRSCardState(ease: 2.5, intervalDays: 6, repetitions: 2, lapses: 0, dueDate: now)
        let missed = SRSScheduler.schedule(learned, grade: .again, now: now, calendar: calendar)
        #expect(missed.repetitions == 0)
        #expect(missed.intervalDays == 1)
        #expect(missed.lapses == 1)
        #expect(missed.ease < learned.ease)
        #expect(missed.ease >= SRSScheduler.minimumEase)
    }

    @Test func easeNeverDropsBelowTheFloor() {
        var state = SRSCardState(ease: 1.3)
        for _ in 0..<8 {
            state = SRSScheduler.schedule(state, grade: .again, now: now, calendar: calendar)
        }
        #expect(state.ease == SRSScheduler.minimumEase)
    }

    @Test func conversationGradeMapsCorrectAndIncorrect() {
        #expect(SRSScheduler.grade(correct: true) == .good)
        #expect(SRSScheduler.grade(correct: false) == .again)
    }

    @Test func fourImmediateGoodReviewsPushTheIntervalFarOut() {
        var state = SRSCardState(dueDate: now)
        for _ in 0..<4 {
            state = SRSScheduler.schedule(state, grade: .good, now: now, calendar: calendar)
        }
        #expect(state.repetitions == 4)
        #expect(state.intervalDays >= 30)
    }
}
