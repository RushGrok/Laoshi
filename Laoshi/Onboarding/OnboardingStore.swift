import Foundation

/// First-run onboarding is shown once. Skip and finish both count as shown.
struct OnboardingStore {
    static let completedKey = "laoshi.onboarding.completed"
    static let skipArgument = "-skipOnboarding"
    static let resetArgument = "-resetOnboarding"

    private let defaults: UserDefaults
    private let arguments: [String]
    private let isRunningTests: Bool

    init(
        defaults: UserDefaults = .standard,
        arguments: [String] = ProcessInfo.processInfo.arguments,
        isRunningTests: Bool = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    ) {
        self.defaults = defaults
        self.arguments = arguments
        self.isRunningTests = isRunningTests
        if arguments.contains(Self.resetArgument) {
            defaults.removeObject(forKey: Self.completedKey)
        }
    }

    var hasCompleted: Bool {
        defaults.bool(forKey: Self.completedKey)
    }

    /// Unit tests and an explicit skip flag keep the home screen reachable.
    var shouldShow: Bool {
        if isRunningTests { return false }
        if arguments.contains(Self.skipArgument) { return false }
        return !hasCompleted
    }

    func markCompleted() {
        defaults.set(true, forKey: Self.completedKey)
    }
}
