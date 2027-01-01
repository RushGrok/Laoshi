import Foundation
import SwiftData

/// Singleton practice stats used for streak and LevelAdjuster.
@Model
final class LearnerRecord {
    var currentStreak: Int
    var longestStreak: Int
    var lastPracticeDay: Date?
    var totalTurns: Int

    init(
        currentStreak: Int = 0,
        longestStreak: Int = 0,
        lastPracticeDay: Date? = nil,
        totalTurns: Int = 0
    ) {
        self.currentStreak = currentStreak
        self.longestStreak = longestStreak
        self.lastPracticeDay = lastPracticeDay
        self.totalTurns = totalTurns
    }

    /// Marks practice on `now`. Same calendar day keeps the streak; a skipped
    /// day resets it to 1.
    func markPractice(on now: Date = .now, calendar: Calendar = .current) {
        totalTurns += 1
        let today = calendar.startOfDay(for: now)
        guard let last = lastPracticeDay else {
            currentStreak = 1
            longestStreak = max(longestStreak, 1)
            lastPracticeDay = today
            return
        }

        let lastDay = calendar.startOfDay(for: last)
        if lastDay == today {
            lastPracticeDay = today
            return
        }

        let yesterday = calendar.date(byAdding: .day, value: -1, to: today)
        if lastDay == yesterday {
            currentStreak += 1
        } else {
            currentStreak = 1
        }
        longestStreak = max(longestStreak, currentStreak)
        lastPracticeDay = today
    }
}
