import Foundation
import SwiftData

@Model
final class KnownWord {
    #Index<KnownWord>([\.dueDate], [\.lastSeen], [\.hanzi])

    @Attribute(.unique) var hanzi: String
    var pinyin: String
    var english: String
    var timesSeen: Int
    var timesCorrect: Int
    var lastSeen: Date
    /// SM-2 ease factor. Starts at 2.5 and never drops below 1.3.
    var ease: Double = 2.5
    /// Days until the next scheduled review after the last grade.
    var intervalDays: Int = 0
    /// When this word should come back in conversation or spoken review.
    var dueDate: Date = Date.now
    /// Failed recalls. SM-2 resets repetitions on a lapse.
    var lapses: Int = 0
    /// Consecutive successful recalls.
    var repetitions: Int = 0
    /// Last conversational or review lapse. Used to cap conversation lapses at one per day.
    var lastLapseAt: Date?

    init(
        hanzi: String,
        pinyin: String,
        english: String,
        timesSeen: Int = 0,
        timesCorrect: Int = 0,
        lastSeen: Date = .now,
        ease: Double = SRSScheduler.defaultEase,
        intervalDays: Int = 0,
        dueDate: Date? = nil,
        lapses: Int = 0,
        repetitions: Int = 0,
        lastLapseAt: Date? = nil
    ) {
        self.hanzi = hanzi
        self.pinyin = pinyin
        self.english = english
        self.timesSeen = timesSeen
        self.timesCorrect = timesCorrect
        self.lastSeen = lastSeen
        self.ease = ease
        self.intervalDays = intervalDays
        self.dueDate = dueDate ?? lastSeen
        self.lapses = lapses
        self.repetitions = repetitions
        self.lastLapseAt = lastLapseAt
    }

    var srsState: SRSCardState {
        get {
            SRSCardState(
                ease: ease,
                intervalDays: intervalDays,
                repetitions: repetitions,
                lapses: lapses,
                dueDate: dueDate
            )
        }
        set {
            ease = newValue.ease
            intervalDays = newValue.intervalDays
            repetitions = newValue.repetitions
            lapses = newValue.lapses
            dueDate = newValue.dueDate
        }
    }

    /// Spoken review always grades. Conversation uses `applyConversation`.
    func apply(grade: SRSGrade, now: Date = .now, calendar: Calendar = .current) {
        srsState = SRSScheduler.schedule(srsState, grade: grade, now: now, calendar: calendar)
        lastSeen = now
        if !grade.passed {
            lastLapseAt = now
        }
    }

    /// Conversation grading. A pass advances SM-2 only when the word is due.
    /// A fail applies at most one lapse per calendar day.
    func applyConversation(correct: Bool, now: Date = .now, calendar: Calendar = .current) {
        lastSeen = now
        if correct {
            guard dueDate <= now else { return }
            apply(grade: .good, now: now, calendar: calendar)
            return
        }
        if let lastLapseAt, calendar.isDate(lastLapseAt, inSameDayAs: now) {
            return
        }
        apply(grade: .again, now: now, calendar: calendar)
    }
}
