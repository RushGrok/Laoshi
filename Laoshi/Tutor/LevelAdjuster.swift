import Foundation

/// Moves `LearnerLevel` from recent accuracy, with hysteresis so the level
/// does not flap after a single lucky or unlucky turn.
struct LevelAdjuster: Sendable, Equatable {
    var windowSize: Int
    var minSamples: Int
    var promoteAccuracy: Double
    var demoteAccuracy: Double
    var cooldownTurns: Int

    init(
        windowSize: Int = 8,
        minSamples: Int = 6,
        promoteAccuracy: Double = 0.85,
        demoteAccuracy: Double = 0.40,
        cooldownTurns: Int = 4
    ) {
        self.windowSize = windowSize
        self.minSamples = minSamples
        self.promoteAccuracy = promoteAccuracy
        self.demoteAccuracy = demoteAccuracy
        self.cooldownTurns = cooldownTurns
    }

    /// `recent` is oldest-first; only the last `windowSize` samples are used.
    /// `turnsSinceChange` is the number of scored turns since the last level move.
    func adjustedLevel(
        current: LearnerLevel,
        recent: [Bool],
        turnsSinceChange: Int
    ) -> LearnerLevel {
        adjustedLevel(
            current: current,
            recent: recent,
            turnsSinceChange: turnsSinceChange,
            progress: nil
        )
    }

    /// Same as `adjustedLevel(current:recent:turnsSinceChange:)`, with memory
    /// stats. Recurring unresolved mistakes hold a promotion until they settle.
    func adjustedLevel(
        current: LearnerLevel,
        recent: [Bool],
        turnsSinceChange: Int,
        progress: LearnerProgressSnapshot?
    ) -> LearnerLevel {
        guard turnsSinceChange >= cooldownTurns else { return current }

        let window = Array(recent.suffix(windowSize))
        guard window.count >= minSamples else { return current }

        let accuracy = Double(window.filter { $0 }.count) / Double(window.count)
        if accuracy >= promoteAccuracy {
            if let progress, progress.topMistakes.contains(where: { $0.repeatCount >= 3 }) {
                return current
            }
            return current.promoted()
        }
        if accuracy <= demoteAccuracy {
            return current.demoted()
        }
        return current
    }

    func accuracy(of recent: [Bool]) -> Double {
        let window = Array(recent.suffix(windowSize))
        guard !window.isEmpty else { return 0 }
        return Double(window.filter { $0 }.count) / Double(window.count)
    }
}

extension LearnerLevel {
    func promoted() -> LearnerLevel {
        switch self {
        case .beginner: return .intermediate
        case .intermediate: return .advanced
        case .advanced: return .advanced
        }
    }

    func demoted() -> LearnerLevel {
        switch self {
        case .beginner: return .beginner
        case .intermediate: return .beginner
        case .advanced: return .intermediate
        }
    }
}
