import Foundation
import Testing
@testable import Laoshi

struct OnboardingStoreTests {
    @Test func firstLaunchShowsOnboarding() {
        let defaults = UserDefaults(suiteName: "laoshi.onboarding.first.\(UUID().uuidString)")!
        let store = OnboardingStore(defaults: defaults, arguments: [], isRunningTests: false)
        #expect(store.shouldShow)
        #expect(store.hasCompleted == false)
    }

    @Test func completingOnboardingHidesItOnTheNextLaunch() {
        let defaults = UserDefaults(suiteName: "laoshi.onboarding.done.\(UUID().uuidString)")!
        let store = OnboardingStore(defaults: defaults, arguments: [], isRunningTests: false)
        store.markCompleted()
        #expect(store.hasCompleted)

        let relaunched = OnboardingStore(defaults: defaults, arguments: [], isRunningTests: false)
        #expect(relaunched.shouldShow == false)
        #expect(relaunched.hasCompleted)
    }

    @Test func skipArgumentHidesOnboardingWithoutPersisting() {
        let defaults = UserDefaults(suiteName: "laoshi.onboarding.skip.\(UUID().uuidString)")!
        let store = OnboardingStore(
            defaults: defaults,
            arguments: [OnboardingStore.skipArgument],
            isRunningTests: false
        )
        #expect(store.shouldShow == false)
        #expect(store.hasCompleted == false)
    }

    @Test func resetArgumentClearsACompletedFlag() {
        let defaults = UserDefaults(suiteName: "laoshi.onboarding.reset.\(UUID().uuidString)")!
        defaults.set(true, forKey: OnboardingStore.completedKey)
        let store = OnboardingStore(
            defaults: defaults,
            arguments: [OnboardingStore.resetArgument],
            isRunningTests: false
        )
        #expect(store.hasCompleted == false)
        #expect(store.shouldShow)
    }

    @Test func unitTestsDoNotPresentOnboarding() {
        let defaults = UserDefaults(suiteName: "laoshi.onboarding.tests.\(UUID().uuidString)")!
        let store = OnboardingStore(defaults: defaults, arguments: [], isRunningTests: true)
        #expect(store.shouldShow == false)
    }
}
