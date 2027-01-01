import Foundation

/// Why the runtime picked a model. Tests assert the reason without loading weights.
enum ModelFallbackReason: String, Equatable, Sendable {
    case requested
    case lowMemory
    case preferredNotReady
    case loadFailed
}

struct ModelFallbackDecision: Equatable, Sendable {
    var choice: ModelChoice
    var reason: ModelFallbackReason
}

/// Pure fallback policy for a 4 GB iPad mini.
enum ModelFallback {
    /// Leave headroom above the 1.5B 4-bit weights (~830 MB) for KV cache, UI, and speech.
    static let qwen1_5BMinimumAvailableBytes: UInt64 = 1_400_000_000

    /// Choose 0.5B or 1.5B from readiness, free memory, and a prior load failure.
    ///
    /// - If the caller asked for 0.5B, keep 0.5B.
    /// - If 1.5B is not ready and 0.5B is, use 0.5B.
    /// - If available memory is below ``qwen1_5BMinimumAvailableBytes``, use 0.5B.
    /// - If 1.5B already failed to load, use 0.5B.
    static func decide(
        requested: ModelChoice,
        availableMemoryBytes: UInt64?,
        ready0_5B: Bool,
        ready1_5B: Bool,
        loadFailed: ModelChoice? = nil,
        minimumAvailableBytesFor1_5B: UInt64 = qwen1_5BMinimumAvailableBytes
    ) -> ModelFallbackDecision {
        if requested == .qwen0_5B {
            return ModelFallbackDecision(choice: .qwen0_5B, reason: .requested)
        }

        if loadFailed == .qwen1_5B {
            return ModelFallbackDecision(choice: .qwen0_5B, reason: .loadFailed)
        }

        if !ready1_5B && ready0_5B {
            return ModelFallbackDecision(choice: .qwen0_5B, reason: .preferredNotReady)
        }

        if let availableMemoryBytes, availableMemoryBytes < minimumAvailableBytesFor1_5B {
            return ModelFallbackDecision(choice: .qwen0_5B, reason: .lowMemory)
        }

        return ModelFallbackDecision(choice: .qwen1_5B, reason: .requested)
    }
}
