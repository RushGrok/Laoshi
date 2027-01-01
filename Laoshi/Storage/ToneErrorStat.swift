import Foundation
import SwiftData

/// Per-tone and tone-pair counters. Sprint 8 fills these from pitch tracking.
/// Sprint 9 only stores the rows and exposes record/fetch hooks.
@Model
final class ToneErrorStat {
    #Index<ToneErrorStat>([\.key])

    /// `tone:3` for a single tone, or `pair:3-3` for a tone pair.
    @Attribute(.unique) var key: String
    /// 1...4, or 5 for the neutral tone. 0 when this row is pair-only.
    var tone: Int
    /// First tone of a pair. 0 when this row is a single tone.
    var pairFirst: Int
    /// Second tone of a pair. 0 when this row is a single tone.
    var pairSecond: Int
    var errorCount: Int
    var attemptCount: Int

    init(
        key: String,
        tone: Int = 0,
        pairFirst: Int = 0,
        pairSecond: Int = 0,
        errorCount: Int = 0,
        attemptCount: Int = 0
    ) {
        self.key = key
        self.tone = tone
        self.pairFirst = pairFirst
        self.pairSecond = pairSecond
        self.errorCount = errorCount
        self.attemptCount = attemptCount
    }

    static func toneKey(_ tone: Int) -> String {
        "tone:\(tone)"
    }

    static func pairKey(first: Int, second: Int) -> String {
        "pair:\(first)-\(second)"
    }
}

/// Sendable snapshot of one tone or tone-pair row.
struct ToneErrorStatSnapshot: Sendable, Equatable {
    var key: String
    var tone: Int
    var pairFirst: Int
    var pairSecond: Int
    var errorCount: Int
    var attemptCount: Int

    var errorRate: Double {
        guard attemptCount > 0 else { return 0 }
        return Double(errorCount) / Double(attemptCount)
    }
}

/// Persistence seam for sprint 8. Safe to call with empty data today.
enum ToneStatsStore {
    static func recordToneAttempt(
        tone: Int,
        correct: Bool,
        in context: ModelContext
    ) throws {
        try record(key: ToneErrorStat.toneKey(tone), tone: tone, pairFirst: 0, pairSecond: 0, correct: correct, in: context)
    }

    static func recordTonePairAttempt(
        first: Int,
        second: Int,
        correct: Bool,
        in context: ModelContext
    ) throws {
        try record(
            key: ToneErrorStat.pairKey(first: first, second: second),
            tone: 0,
            pairFirst: first,
            pairSecond: second,
            correct: correct,
            in: context
        )
    }

    static func snapshots(in context: ModelContext) throws -> [ToneErrorStatSnapshot] {
        let rows = try context.fetch(FetchDescriptor<ToneErrorStat>())
        return rows
            .map {
                ToneErrorStatSnapshot(
                    key: $0.key,
                    tone: $0.tone,
                    pairFirst: $0.pairFirst,
                    pairSecond: $0.pairSecond,
                    errorCount: $0.errorCount,
                    attemptCount: $0.attemptCount
                )
            }
            .sorted { $0.key < $1.key }
    }

    private static func record(
        key: String,
        tone: Int,
        pairFirst: Int,
        pairSecond: Int,
        correct: Bool,
        in context: ModelContext
    ) throws {
        let target = key
        var descriptor = FetchDescriptor<ToneErrorStat>(
            predicate: #Predicate { $0.key == target }
        )
        descriptor.fetchLimit = 1
        if let existing = try context.fetch(descriptor).first {
            existing.attemptCount += 1
            if !correct {
                existing.errorCount += 1
            }
        } else {
            context.insert(
                ToneErrorStat(
                    key: key,
                    tone: tone,
                    pairFirst: pairFirst,
                    pairSecond: pairSecond,
                    errorCount: correct ? 0 : 1,
                    attemptCount: 1
                )
            )
        }
    }
}
