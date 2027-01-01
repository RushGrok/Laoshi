import Foundation
import Synchronization

public enum ModelChoice: String, CaseIterable, Codable, Sendable {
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
    /// Spoken-reply cap and MLX allocator cache. Mock runtimes ignore this.
    func applyRuntimeLimits(maxTokens: Int, cacheLimitBytes: Int)
}

extension LLMService {
    func applyRuntimeLimits(maxTokens: Int, cacheLimitBytes: Int) {
        _ = maxTokens
        _ = cacheLimitBytes
    }
}

/// Placeholder runtime that streams a canned Chinese reply one token at a time.
final class MockLLMService: LLMService, Sendable {
    private struct State: Sendable {
        var loadedModel: ModelChoice?
        var isCancelled = false
    }

    private let state = Mutex(State())
    private let firstTokenDelay: Duration
    private let tokenDelay: Duration

    init(
        firstTokenDelay: Duration = MockLLMService.defaultFirstTokenDelay,
        tokenDelay: Duration = MockLLMService.defaultTokenDelay
    ) {
        self.firstTokenDelay = firstTokenDelay
        self.tokenDelay = tokenDelay
    }

    /// App defaults mimic a small on-device model so streaming is visible.
    static var defaultFirstTokenDelay: Duration {
        if ProcessInfo.processInfo.arguments.contains("-slowMockStream") {
            return .milliseconds(450)
        }
        return .milliseconds(240)
    }

    static var defaultTokenDelay: Duration {
        if ProcessInfo.processInfo.arguments.contains("-slowMockStream") {
            return .milliseconds(90)
        }
        return .milliseconds(48)
    }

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
            let reply = Self.tokenize(Self.structuredReply(for: prompt, level: Self.level(in: prompt)))
            let firstDelay = firstTokenDelay
            let delay = tokenDelay
            let task = Task {
                for (index, token) in reply.enumerated() {
                    if Task.isCancelled || self.isCancelled {
                        continuation.finish()
                        return
                    }
                    do {
                        try await Task.sleep(for: index == 0 ? firstDelay : delay)
                    } catch {
                        continuation.finish()
                        return
                    }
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
        state.withLock { state in
            state.isCancelled = true
        }
    }

    private var isCancelled: Bool {
        state.withLock { state in
            state.isCancelled
        }
    }

    static func cannedReply(for prompt: String) -> String {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.contains("你好") || Self.containsWholeWord(trimmed, "hello")
            || Self.containsWholeWord(trimmed, "hi")
        {
            return "你好！我是你的中文老师。今天我们慢慢说，好吗？"
        }
        if trimmed.contains("谢谢") || Self.containsWholeWord(trimmed, "thank")
            || Self.containsWholeWord(trimmed, "thanks")
        {
            return "很好！请再说一次，好吗？"
        }
        if trimmed.isEmpty {
            return "没关系，慢慢来。请跟我读：你好。"
        }
        return "我听懂了。我们继续练习吧。你想说什么？"
    }

    static func tokenize(_ text: String) -> [String] {
        text.map { String($0) }
    }

    /// Matches an English word on letter boundaries so "hi" does not hit "this" or "Chinese".
    static func containsWholeWord(_ text: String, _ word: String) -> Bool {
        let pattern = "\\b\(NSRegularExpression.escapedPattern(for: word))\\b"
        return text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
}
