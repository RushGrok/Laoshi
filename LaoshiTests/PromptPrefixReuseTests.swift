import Foundation
import Testing
@testable import Laoshi

struct PromptPrefixReuseTests {
    @Test func commonPrefixStopsAtTheFirstDifference() {
        #expect(PromptPrefixReuse.commonPrefixLength([1, 2, 3, 4], [1, 2, 9]) == 2)
        #expect(PromptPrefixReuse.commonPrefixLength([1, 2], [1, 2]) == 2)
        #expect(PromptPrefixReuse.commonPrefixLength([7], [8]) == 0)
        #expect(PromptPrefixReuse.commonPrefixLength([], [1]) == 0)
    }

    @Test func reuseTrimsGeneratedTokensAndKeepsTheSharedPromptPrefix() {
        let cached = [10, 20, 30, 40, 50]
        let next = [10, 20, 30, 99]
        let plan = PromptPrefixReuse.plan(
            cachedTokens: cached,
            cacheOffset: cached.count,
            newTokens: next,
            cacheIsTrimmable: true
        )
        #expect(plan == .reuse(prefixLength: 3, trimCount: 2, remainingTokens: [99]))
    }

    @Test func identicalPromptStillLeavesOneTokenToPrefill() {
        let tokens = [1, 2, 3]
        let plan = PromptPrefixReuse.plan(
            cachedTokens: tokens,
            cacheOffset: tokens.count,
            newTokens: tokens,
            cacheIsTrimmable: true
        )
        #expect(plan == .reuse(prefixLength: 2, trimCount: 1, remainingTokens: [3]))
    }

    @Test func rebuildsWhenTheCacheCannotTrimOrTheLedgerDiverges() {
        let tokens = [1, 2, 3]
        #expect(
            PromptPrefixReuse.plan(
                cachedTokens: tokens,
                cacheOffset: tokens.count,
                newTokens: [1, 2, 4],
                cacheIsTrimmable: false
            ) == .rebuild
        )
        #expect(
            PromptPrefixReuse.plan(
                cachedTokens: tokens,
                cacheOffset: 2,
                newTokens: [1, 2, 4],
                cacheIsTrimmable: true
            ) == .rebuild
        )
        #expect(
            PromptPrefixReuse.plan(
                cachedTokens: tokens,
                cacheOffset: tokens.count,
                newTokens: [9, 9, 9],
                cacheIsTrimmable: true
            ) == .rebuild
        )
    }

    @Test func ledgerKeepsOnlyGeneratedTokensTheCacheCommitted() {
        let ledger = PromptPrefixReuse.ledgerAfterGeneration(
            promptTokens: [1, 2, 3],
            generatedTokens: [8, 9, 10],
            processedTokenCount: 5
        )
        #expect(ledger == [1, 2, 3, 8, 9])
    }

    @Test func ledgerRebuildsWhenTheCacheOffsetCannotBeProved() {
        #expect(
            PromptPrefixReuse.ledgerAfterGeneration(
                promptTokens: [1, 2],
                generatedTokens: [3],
                processedTokenCount: 1
            ).isEmpty
        )
        #expect(
            PromptPrefixReuse.ledgerAfterGeneration(
                promptTokens: [1, 2],
                generatedTokens: [3],
                processedTokenCount: 8
            ).isEmpty
        )
    }
}
