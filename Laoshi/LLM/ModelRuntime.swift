import Foundation

enum ModelChoice: String, CaseIterable, Sendable {
    case qwen0_5B
    case qwen1_5B
    // 3B may come later for 8 GB devices.

    static let `default` = ModelChoice.qwen1_5B

    /// Sprint 2 runtime test uses the tiny 0.5B model so it fits on a 4 GB iPad mini.
    static let runtimeTest = ModelChoice.qwen0_5B

    var huggingFaceID: String {
        switch self {
        case .qwen0_5B:
            "mlx-community/Qwen2.5-0.5B-Instruct-4bit"
        case .qwen1_5B:
            "mlx-community/Qwen2.5-1.5B-Instruct-4bit"
        }
    }

    var displayName: String {
        switch self {
        case .qwen0_5B:
            "Qwen2.5 0.5B Instruct (4-bit)"
        case .qwen1_5B:
            "Qwen2.5 1.5B Instruct (4-bit)"
        }
    }
}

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
        "MLX needs the iPhone or iPad GPU. The simulator can build and show this screen, but it cannot load or run the model. Use the iPad mini or iPhone."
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

    static let runtimeTest = GenerationRequest(
        systemPrompt: """
        You are Teacher Colton, a friendly Chinese tutor. \
        Reply in simple Chinese. Always include Chinese characters, pinyin with tone marks, and an English translation. \
        Keep the answer short.
        """,
        userPrompt: """
        Please introduce yourself in simple Chinese. \
        Include the Chinese characters, pinyin with tones, and an English translation.
        """,
        maxTokens: 220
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

/// On-device model download, load, and generation. Later sprints can grow this
/// into the download manager and streaming chat runtime.
protocol ModelRuntime: AnyObject, Sendable {
    func load(
        model: ModelChoice,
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
        progress: @escaping @Sendable (ModelLoadProgress) -> Void
    ) async throws -> TimeInterval {
        _ = model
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
