import Foundation

enum ModelChoice: String, CaseIterable, Sendable {
    case qwen0_5B
    case qwen1_5B
    case qwen3B

    static let `default` = ModelChoice.qwen1_5B
}

protocol LLMService: AnyObject {
    func load(model: ModelChoice) async throws
    func unload() async
    func generate(prompt: String) -> AsyncThrowingStream<String, Error>
    func cancel()
}

/// Placeholder runtime that streams a canned Chinese reply one token at a time.
final class MockLLMService: LLMService {
    private var loadedModel: ModelChoice?
    private var isCancelled = false

    func load(model: ModelChoice) async throws {
        loadedModel = model
        isCancelled = false
    }

    func unload() async {
        loadedModel = nil
        isCancelled = true
    }

    func generate(prompt: String) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let reply = Self.cannedReply(for: prompt)
            let task = Task {
                for token in reply {
                    if Task.isCancelled || self.isCancelled {
                        continuation.finish()
                        return
                    }
                    continuation.yield(token)
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    func cancel() {
        isCancelled = true
    }

    private static func cannedReply(for prompt: String) -> [String] {
        _ = prompt
        return ["你好！", "我是", "Colton", "老師。"]
    }
}
