import Foundation

/// Pure TTFT / TPS math so tests do not depend on wall-clock timing.
enum GenerationMetricsMath {
    /// Time from generation start until the first streamed token.
    static func timeToFirstToken(start: Duration, firstToken: Duration) -> Duration {
        firstToken - start
    }

    /// Decode speed after the first token. A single token reports 0.
    static func tokensPerSecond(
        tokenCount: Int,
        firstToken: Duration,
        lastToken: Duration
    ) -> Double {
        guard tokenCount >= 2 else { return 0 }
        let elapsed = lastToken - firstToken
        let seconds = elapsed.seconds
        guard seconds > 0 else { return 0 }
        return Double(tokenCount - 1) / seconds
    }
}

extension Duration {
    var seconds: Double {
        let components = self.components
        return Double(components.seconds) + Double(components.attoseconds) / 1e18
    }

    var milliseconds: Double {
        seconds * 1_000
    }
}

/// Running meter for one generation. Offsets are measured from `start`.
struct GenerationMeter: Equatable, Sendable {
    private(set) var tokenCount = 0
    private(set) var startOffset: Duration?
    private(set) var firstTokenOffset: Duration?
    private(set) var lastTokenOffset: Duration?

    mutating func start(at offset: Duration = .zero) {
        tokenCount = 0
        startOffset = offset
        firstTokenOffset = nil
        lastTokenOffset = nil
    }

    mutating func recordToken(at offset: Duration) {
        tokenCount += 1
        if firstTokenOffset == nil {
            firstTokenOffset = offset
        }
        lastTokenOffset = offset
    }

    var timeToFirstToken: Duration? {
        guard let startOffset, let firstTokenOffset else { return nil }
        return GenerationMetricsMath.timeToFirstToken(start: startOffset, firstToken: firstTokenOffset)
    }

    var tokensPerSecond: Double {
        guard let firstTokenOffset, let lastTokenOffset else { return 0 }
        return GenerationMetricsMath.tokensPerSecond(
            tokenCount: tokenCount,
            firstToken: firstTokenOffset,
            lastToken: lastTokenOffset
        )
    }
}

/// Snapshot shown by the debug overlay.
struct GenerationMetricsSnapshot: Equatable, Sendable {
    var timeToFirstToken: Duration?
    var tokensPerSecond: Double
    var tokenCount: Int
    var peakMemoryBytes: UInt64?

    static let empty = GenerationMetricsSnapshot(
        timeToFirstToken: nil,
        tokensPerSecond: 0,
        tokenCount: 0,
        peakMemoryBytes: nil
    )

    init(
        timeToFirstToken: Duration?,
        tokensPerSecond: Double,
        tokenCount: Int,
        peakMemoryBytes: UInt64? = nil
    ) {
        self.timeToFirstToken = timeToFirstToken
        self.tokensPerSecond = tokensPerSecond
        self.tokenCount = tokenCount
        self.peakMemoryBytes = peakMemoryBytes
    }

    init(meter: GenerationMeter, peakMemoryBytes: UInt64? = nil) {
        self.timeToFirstToken = meter.timeToFirstToken
        self.tokensPerSecond = meter.tokensPerSecond
        self.tokenCount = meter.tokenCount
        self.peakMemoryBytes = peakMemoryBytes
    }
}

/// Batches streamed tokens so the UI can flush on a timer instead of per token.
struct TokenBatcher: Equatable, Sendable {
    private(set) var pending = ""

    mutating func append(_ token: String) {
        pending += token
    }

    mutating func flush() -> String {
        let chunk = pending
        pending = ""
        return chunk
    }

    var hasPending: Bool {
        !pending.isEmpty
    }
}
