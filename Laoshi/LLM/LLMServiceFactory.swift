import Foundation

enum LLMServiceFactory {
    static func make(
        defaults: UserDefaults = .standard,
        locator: any ModelLocator
    ) -> any LLMService {
        switch LLMRuntimeAvailability.resolvedKind(defaults: defaults) {
        case .mock:
            MockLLMService()
        case .mlx:
            MLXLLMService(locator: locator)
        }
    }
}
