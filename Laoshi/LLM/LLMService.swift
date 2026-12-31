import Foundation
import Synchronization

enum ModelChoice: String, CaseIterable, Sendable {
    case qwen0_5B
    case qwen1_5B
    // 3B may come later for 8 GB devices.

    static let `default` = ModelChoice.qwen1_5B
}

protocol LLMService: AnyObject, Sendable {
    func load(model: ModelChoice) async throws
    func unload() async
    func generate(prompt: String) -> AsyncThrowingStream<String, Error>
    func cancel()
}

/// Placeholder runtime that streams a canned Chinese reply one token at a time.
final class MockLLMService: LLMService, Sendable {
    private struct State: Sendable {
        var loadedModel: ModelChoice?
        var isCancelled = false
    }

    private let state = Mutex(State())

    func load(model: ModelChoice) async throws {
        state.withLock { state in
            state.loadedModel = model
            state.isCancelled = false
        }
    }

    func unload() async {
        state.withLock { state in
            state.loadedModel = nil
            state.isCancelled = true
        }
    }

    func generate(prompt: String) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            state.withLock { state in
                state.isCancelled = false
            }
            let reply = Self.cannedReply(for: prompt)
            let task = Task {
                for token in reply {
                    if Task.isCancelled || self.isCancelled {
                        continuation.finish()
                        return
                    }
                    continuation.yield(token)
                    try? await Task.sleep(for: .milliseconds(80))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    func cancel() {
        state.withLock { state in
            state.isCancelled = true
        }
    }

    private var isCancelled: Bool {
        state.withLock { state in
            state.isCancelled
        }
    }

    private static func cannedReply(for prompt: String) -> [String] {
        _ = prompt
        return ["你", "好", "！", "…"]
    }
}
