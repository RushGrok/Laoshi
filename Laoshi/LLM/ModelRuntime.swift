import Foundation

enum LLMRuntimeAvailability: Sendable {
    /// MLX needs a real Metal GPU. The iOS Simulator does not provide one.
    static var isSupported: Bool {
        #if targetEnvironment(simulator)
        false
        #else
        true
        #endif
    }

    static let unsupportedTitle = "Run this on a real device"
    static let unsupportedMessage =
        "MLX needs the iPhone or iPad GPU. The simulator can download the model and show this screen, but it cannot load or run the weights. Use the iPhone 17 or iPad mini."
}

struct ModelLoadProgress: Sendable, Equatable {
    enum Phase: String, Sendable {
        case downloading
        case loadingWeights
    }

    var phase: Phase
    var fractionCompleted: Double

    var percentText: String {
        let clamped = min(max(fractionCompleted, 0), 1)
        return "\(Int((clamped * 100).rounded()))%"
    }
}

struct GenerationMetrics: Sendable, Equatable {
    var loadTime: TimeInterval
    var timeToFirstToken: TimeInterval
    var tokensGenerated: Int
    var tokensPerSecond: Double
}

struct GenerationRequest: Sendable, Equatable {
    var systemPrompt: String
    var userPrompt: String
    var maxTokens: Int

    /// Sprint 2 used 220 tokens; short answers were often the prompt, but the cap
    /// is raised so Teacher Colton can finish a full Chinese / pinyin / English reply.
    static let defaultMaxTokens = 512

    static let tutorSystemPrompt = """
        You are Teacher Colton, a friendly Chinese tutor. \
        Answer the learner in a complete reply. \
        Always include Chinese characters, pinyin with tone marks, and an English translation. \
        Finish every sentence. Do not stop mid-thought.
        """

    static func tutor(userPrompt: String) -> GenerationRequest {
        GenerationRequest(
            systemPrompt: tutorSystemPrompt,
            userPrompt: userPrompt,
            maxTokens: defaultMaxTokens
        )
    }

    static let runtimeTest = GenerationRequest(
        systemPrompt: tutorSystemPrompt,
        userPrompt: """
        Please introduce yourself in simple Chinese. \
        Include the Chinese characters, pinyin with tones, and an English translation.
        """,
        maxTokens: defaultMaxTokens
    )
}

enum ModelRuntimeError: Error, LocalizedError, Equatable {
    case simulatorUnsupported
    case modelNotLoaded
    case cancelled

    var errorDescription: String? {
        switch self {
        case .simulatorUnsupported:
            LLMRuntimeAvailability.unsupportedMessage
        case .modelNotLoaded:
            "Load the model before asking Teacher Colton to answer."
        case .cancelled:
            "Generation was cancelled."
        }
    }
}

/// On-device model load and generation. Downloads are handled by `ModelDownloadManager`.
protocol ModelRuntime: AnyObject, Sendable {
    func load(
        model: ModelChoice,
        from directory: URL,
        progress: @escaping @Sendable (ModelLoadProgress) -> Void
    ) async throws -> TimeInterval

    func generate(
        _ request: GenerationRequest,
        onChunk: @escaping @Sendable (String) -> Void
    ) async throws -> (text: String, metrics: GenerationMetrics)

    func unload() async
    func cancel()
}

enum ModelRuntimeFactory {
    static func make() -> any ModelRuntime {
        if LLMRuntimeAvailability.isSupported {
            MLXModelRuntime()
        } else {
            SimulatorModelRuntime()
        }
    }
}

/// Simulator stand-in that never touches MLX. Keeps the simulator build usable.
final class SimulatorModelRuntime: ModelRuntime, Sendable {
    func load(
        model: ModelChoice,
        from directory: URL,
        progress: @escaping @Sendable (ModelLoadProgress) -> Void
    ) async throws -> TimeInterval {
        _ = model
        _ = directory
        _ = progress
        throw ModelRuntimeError.simulatorUnsupported
    }

    func generate(
        _ request: GenerationRequest,
        onChunk: @escaping @Sendable (String) -> Void
    ) async throws -> (text: String, metrics: GenerationMetrics) {
        _ = request
        _ = onChunk
        throw ModelRuntimeError.simulatorUnsupported
    }

    func unload() async {}

    func cancel() {}
}
