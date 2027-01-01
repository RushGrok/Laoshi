import Foundation

/// SM-2 quality for one recall. Conversation turns map onto this scale.
enum SRSGrade: Int, Sendable, Equatable, Comparable {
    /// Missed the word. Counts as a lapse.
    case again = 1
    /// Recalled with a hint or a weak match.
    case hard = 3
    /// Recalled correctly.
    case good = 4
    /// Recalled easily, for example an exact hanzi match in review.
    case easy = 5

    static func < (lhs: SRSGrade, rhs: SRSGrade) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    var passed: Bool { rawValue >= 3 }
}

/// Snapshot of the SM-2 fields stored on `KnownWord`.
struct SRSCardState: Sendable, Equatable {
    var ease: Double
    var intervalDays: Int
    var repetitions: Int
    var lapses: Int
    var dueDate: Date

    init(
        ease: Double = SRSScheduler.defaultEase,
        intervalDays: Int = 0,
        repetitions: Int = 0,
        lapses: Int = 0,
        dueDate: Date = .now
    ) {
        self.ease = ease
        self.intervalDays = intervalDays
        self.repetitions = repetitions
        self.lapses = lapses
        self.dueDate = dueDate
    }
}

/// Pure SM-2 scheduler. No SwiftData, so unit tests can drive it with a fixed clock.
enum SRSScheduler {
    static let defaultEase = 2.5
    static let minimumEase = 1.3
    static let firstIntervalDays = 1
    static let secondIntervalDays = 6

    /// Applies one review grade and returns the next card state.
    static func schedule(
        _ state: SRSCardState,
        grade: SRSGrade,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> SRSCardState {
        var next = state
        next.ease = updatedEase(state.ease, grade: grade)

        if grade.passed {
            switch state.repetitions {
            case 0:
                next.intervalDays = firstIntervalDays
            case 1:
                next.intervalDays = secondIntervalDays
            default:
                let scaled = Double(max(state.intervalDays, 1)) * next.ease
                next.intervalDays = max(secondIntervalDays, Int(scaled.rounded()))
            }
            next.repetitions = state.repetitions + 1
        } else {
            next.repetitions = 0
            next.intervalDays = firstIntervalDays
            next.lapses = state.lapses + 1
        }

        next.dueDate = calendar.date(byAdding: .day, value: next.intervalDays, to: now) ?? now
        return next
    }

    /// SuperMemo SM-2 ease update, floored at 1.3.
    static func updatedEase(_ ease: Double, grade: SRSGrade) -> Double {
        let quality = Double(grade.rawValue)
        let delta = 0.1 - (5.0 - quality) * (0.08 + (5.0 - quality) * 0.02)
        return max(minimumEase, ease + delta)
    }

    /// Maps a conversation word attempt onto an SM-2 grade.
    static func grade(correct: Bool) -> SRSGrade {
        correct ? .good : .again
    }
}
