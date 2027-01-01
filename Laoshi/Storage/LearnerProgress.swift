import Foundation
import SwiftData

/// Snapshot LevelAdjuster and the stats screen can read without holding models.
struct LearnerProgressSnapshot: Sendable, Equatable {
    var wordsKnown: Int
    var dueToday: Int
    var streak: Int
    var longestStreak: Int
    var topMistakes: [TeachingMistake]
    var toneStats: [ToneErrorStatSnapshot]

    static let empty = LearnerProgressSnapshot(
        wordsKnown: 0,
        dueToday: 0,
        streak: 0,
        longestStreak: 0,
        topMistakes: [],
        toneStats: []
    )
}

enum LearnerProgress {
    static func snapshot(
        in context: ModelContext,
        now: Date = .now,
        calendar: Calendar = .current,
        mistakeLimit: Int = 5
    ) throws -> LearnerProgressSnapshot {
        let wordsKnown = try countKnownWords(in: context)
        let dueToday = try countDueToday(in: context, now: now, calendar: calendar)
        let record = try fetchRecord(in: context)
        let mistakes = try TeachingPlanProvider.fetchOpenMistakes(in: context, limit: mistakeLimit)
        let tones = try ToneStatsStore.snapshots(in: context)
        return LearnerProgressSnapshot(
            wordsKnown: wordsKnown,
            dueToday: dueToday,
            streak: record?.currentStreak ?? 0,
            longestStreak: record?.longestStreak ?? 0,
            topMistakes: mistakes,
            toneStats: tones
        )
    }

    static func markPractice(in context: ModelContext, now: Date = .now) throws {
        let record = try fetchOrCreateRecord(in: context)
        record.markPractice(on: now)
    }

    static func fetchOrCreateRecord(in context: ModelContext) throws -> LearnerRecord {
        if let existing = try fetchRecord(in: context) {
            return existing
        }
        let created = LearnerRecord()
        context.insert(created)
        return created
    }

    private static func fetchRecord(in context: ModelContext) throws -> LearnerRecord? {
        var descriptor = FetchDescriptor<LearnerRecord>()
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private static func countKnownWords(in context: ModelContext) throws -> Int {
        let descriptor = FetchDescriptor<KnownWord>(
            predicate: #Predicate { $0.timesSeen > 0 }
        )
        return try context.fetchCount(descriptor)
    }

    private static func countDueToday(
        in context: ModelContext,
        now: Date,
        calendar: Calendar
    ) throws -> Int {
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        let due = end
        let descriptor = FetchDescriptor<KnownWord>(
            predicate: #Predicate { $0.dueDate < due }
        )
        return try context.fetchCount(descriptor)
    }
}
