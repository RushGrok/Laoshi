import Foundation

/// How the next prompt should use a stored KV cache.
enum PromptPrefixPlan: Equatable, Sendable {
    /// Prefill the whole prompt into a fresh cache.
    case rebuild
    /// Keep `prefixLength` cached tokens, trim the rest, and prefill `remainingTokens`.
    case reuse(prefixLength: Int, trimCount: Int, remainingTokens: [Int])
}

/// Pure prefix-cache math. MLX trim/prefill stays in `MLXLLMService`.
enum PromptPrefixReuse {
    /// Longest shared leading token run.
    static func commonPrefixLength(_ lhs: [Int], _ rhs: [Int]) -> Int {
        let limit = min(lhs.count, rhs.count)
        var index = 0
        while index < limit, lhs[index] == rhs[index] {
            index += 1
        }
        return index
    }

    /// Decide whether the next prompt can resume from the stored cache.
    ///
    /// `cachedTokens` is the ledger of tokens the cache currently represents,
    /// including generated tokens from the previous reply. `cacheOffset` must
    /// match that ledger or the cache is rebuilt.
    static func plan(
        cachedTokens: [Int],
        cacheOffset: Int,
        newTokens: [Int],
        cacheIsTrimmable: Bool
    ) -> PromptPrefixPlan {
        guard cacheIsTrimmable else { return .rebuild }
        guard !cachedTokens.isEmpty, !newTokens.isEmpty else { return .rebuild }
        guard cacheOffset == cachedTokens.count else { return .rebuild }

        var prefix = commonPrefixLength(cachedTokens, newTokens)
        // TokenIterator needs at least one token to prime the next sample.
        if prefix == newTokens.count {
            prefix -= 1
        }
        guard prefix > 0 else { return .rebuild }

        let trimCount = cacheOffset - prefix
        guard trimCount >= 0 else { return .rebuild }
        let remaining = Array(newTokens.dropFirst(prefix))
        guard !remaining.isEmpty else { return .rebuild }
        return .reuse(prefixLength: prefix, trimCount: trimCount, remainingTokens: remaining)
    }

    /// Tokens the cache should represent after a finished reply.
    /// `processedTokenCount` is the cache offset after generation.
    static func ledgerAfterGeneration(
        promptTokens: [Int],
        generatedTokens: [Int],
        processedTokenCount: Int
    ) -> [Int] {
        let promptCount = promptTokens.count
        guard processedTokenCount >= promptCount else { return [] }
        let committed = processedTokenCount - promptCount
        guard committed <= generatedTokens.count else { return [] }
        return promptTokens + generatedTokens.prefix(committed)
    }
}
