import Foundation
import Testing
@testable import Laoshi

struct ThermalPowerPolicyTests {
    @Test func nominalKeepsRequestedModelAndFullReplyBudget() {
        let decision = ThermalPowerPolicy.decide(
            ThermalPowerConditions(
                thermalState: .nominal,
                isLowPowerMode: false,
                requestedModel: .qwen1_5B,
                ready0_5B: true,
                ready1_5B: true
            )
        )
        #expect(decision.model == .qwen1_5B)
        #expect(decision.maxTokens == ThermalPowerPolicy.nominalMaxTokens)
        #expect(decision.cacheLimitBytes == ThermalPowerPolicy.nominalCacheLimitBytes)
        #expect(decision.idleUnloadDelay == ThermalPowerPolicy.nominalIdleUnloadDelay)
        #expect(decision.droppedToSmallModel == false)
        #expect(decision.shortenedReplies == false)
    }

    @Test func seriousThermalDropsToReady0_5BAndShortensReplies() {
        let decision = ThermalPowerPolicy.decide(
            ThermalPowerConditions(
                thermalState: .serious,
                isLowPowerMode: false,
                requestedModel: .qwen1_5B,
                ready0_5B: true,
                ready1_5B: true
            )
        )
        #expect(decision.model == .qwen0_5B)
        #expect(decision.maxTokens == ThermalPowerPolicy.constrainedMaxTokens)
        #expect(decision.droppedToSmallModel)
        #expect(decision.shortenedReplies)
        #expect(decision.idleUnloadDelay == ThermalPowerPolicy.constrainedIdleUnloadDelay)
    }

    @Test func criticalThermalUsesSmallestBudget() {
        let decision = ThermalPowerPolicy.decide(
            ThermalPowerConditions(
                thermalState: .critical,
                isLowPowerMode: false,
                requestedModel: .qwen1_5B,
                ready0_5B: true,
                ready1_5B: true
            )
        )
        #expect(decision.model == .qwen0_5B)
        #expect(decision.maxTokens == ThermalPowerPolicy.criticalMaxTokens)
        #expect(decision.cacheLimitBytes == ThermalPowerPolicy.criticalCacheLimitBytes)
        #expect(decision.idleUnloadDelay == ThermalPowerPolicy.criticalIdleUnloadDelay)
    }

    @Test func lowPowerModeShortensRepliesEvenWhenCool() {
        let decision = ThermalPowerPolicy.decide(
            ThermalPowerConditions(
                thermalState: .fair,
                isLowPowerMode: true,
                requestedModel: .qwen1_5B,
                ready0_5B: true,
                ready1_5B: true
            )
        )
        #expect(decision.model == .qwen0_5B)
        #expect(decision.shortenedReplies)
        #expect(decision.maxTokens == ThermalPowerPolicy.constrainedMaxTokens)
    }

    @Test func staysOn1_5BWhen0_5BIsNotReady() {
        let decision = ThermalPowerPolicy.decide(
            ThermalPowerConditions(
                thermalState: .serious,
                isLowPowerMode: true,
                requestedModel: .qwen1_5B,
                ready0_5B: false,
                ready1_5B: true
            )
        )
        #expect(decision.model == .qwen1_5B)
        #expect(decision.droppedToSmallModel == false)
        #expect(decision.shortenedReplies)
    }

    @Test func explicit0_5BRequestIsHonoredWhenHot() {
        let decision = ThermalPowerPolicy.decide(
            ThermalPowerConditions(
                thermalState: .critical,
                isLowPowerMode: true,
                requestedModel: .qwen0_5B,
                ready0_5B: true,
                ready1_5B: true
            )
        )
        #expect(decision.model == .qwen0_5B)
        #expect(decision.droppedToSmallModel == false)
    }
}
