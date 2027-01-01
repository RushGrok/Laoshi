import Foundation

enum LLMRuntimeKind: String, CaseIterable, Sendable {
    case mock
    case mlx
}

enum LLMRuntimeAvailability {
    /// MLX needs a real Metal GPU. The iOS Simulator does not provide one.
    static var isMLXSupported: Bool {
        #if targetEnvironment(simulator)
        false
        #else
        true
        #endif
    }

    static let useMLXDefaultsKey = "useMLXRuntime"
    static let forceMockArgument = "-useMockLLM"
    static let forceMLXArgument = "-useMLXLLM"

    /// Simulator and unit tests always stay on the mock. On device, Settings
    /// (or a launch argument) chooses Mock vs MLX. Device default is MLX.
    static func resolvedKind(
        defaults: UserDefaults = .standard,
        arguments: [String] = ProcessInfo.processInfo.arguments,
        isSimulator: Bool = !LLMRuntimeAvailability.isMLXSupported,
        isRunningTests: Bool = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    ) -> LLMRuntimeKind {
        if isSimulator || isRunningTests {
            return .mock
        }
        if arguments.contains(forceMockArgument) {
            return .mock
        }
        if arguments.contains(forceMLXArgument) {
            return .mlx
        }
        if defaults.object(forKey: useMLXDefaultsKey) == nil {
            return .mlx
        }
        return defaults.bool(forKey: useMLXDefaultsKey) ? .mlx : .mock
    }
}
