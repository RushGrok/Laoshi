import Foundation

public protocol ModelLocator: Sendable {
    /// Dir with config.json, tokenizer files, *.safetensors. Throws .notAvailable until fully downloaded + verified.
    func localModelDirectory(for choice: ModelChoice) async throws -> URL
    func isReady(_ choice: ModelChoice) async -> Bool
}

public enum ModelLocatorError: Error {
    case notAvailable(ModelChoice)
}

extension ModelChoice {
    /// mlx-community/Qwen2.5-{0.5B,1.5B}-Instruct-4bit
    public var huggingFaceRepoID: String {
        switch self {
        case .qwen0_5B:
            "mlx-community/Qwen2.5-0.5B-Instruct-4bit"
        case .qwen1_5B:
            "mlx-community/Qwen2.5-1.5B-Instruct-4bit"
        }
    }
}
