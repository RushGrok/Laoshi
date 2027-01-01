import Foundation

/// Device conditions that change how hard the tutor should work.
struct ThermalPowerConditions: Equatable, Sendable {
    var thermalState: ProcessInfo.ThermalState
    var isLowPowerMode: Bool
    var requestedModel: ModelChoice
    var ready0_5B: Bool
    var ready1_5B: Bool

    init(
        thermalState: ProcessInfo.ThermalState = .nominal,
        isLowPowerMode: Bool = false,
        requestedModel: ModelChoice = .default,
        ready0_5B: Bool = true,
        ready1_5B: Bool = true
    ) {
        self.thermalState = thermalState
        self.isLowPowerMode = isLowPowerMode
        self.requestedModel = requestedModel
        self.ready0_5B = ready0_5B
        self.ready1_5B = ready1_5B
    }
}

/// Runtime knobs chosen from thermal state and Low Power Mode.
struct ThermalPowerDecision: Equatable, Sendable {
    var model: ModelChoice
    var maxTokens: Int
    var cacheLimitBytes: Int
    var idleUnloadDelay: Duration
    var droppedToSmallModel: Bool
    var shortenedReplies: Bool
}

/// Pure policy so tests can lock thermal and Low Power Mode behavior
/// without loading a model or reading the real device.
enum ThermalPowerPolicy {
    static let nominalMaxTokens = 160
    static let constrainedMaxTokens = 96
    static let criticalMaxTokens = 64

    static let nominalCacheLimitBytes = 20 * 1024 * 1024
    static let constrainedCacheLimitBytes = 12 * 1024 * 1024
    static let criticalCacheLimitBytes = 8 * 1024 * 1024

    static let nominalIdleUnloadDelay: Duration = .seconds(120)
    static let constrainedIdleUnloadDelay: Duration = .seconds(60)
    static let criticalIdleUnloadDelay: Duration = .seconds(30)

    /// Choose model, reply length, MLX cache, and idle unload from device pressure.
    ///
    /// - `.serious` or Low Power Mode prefers 0.5B when that model is already on device,
    ///   and shortens spoken replies.
    /// - `.critical` always prefers 0.5B when it is ready, shortens replies further,
    ///   and unloads sooner.
    /// - Memory fallback still runs later inside `MLXLLMService.load`.
    static func decide(_ conditions: ThermalPowerConditions) -> ThermalPowerDecision {
        let pressure = pressureLevel(conditions)
        let model = preferredModel(conditions: conditions, pressure: pressure)
        let maxTokens: Int
        let cacheLimitBytes: Int
        let idleUnloadDelay: Duration
        switch pressure {
        case .nominal:
            maxTokens = nominalMaxTokens
            cacheLimitBytes = nominalCacheLimitBytes
            idleUnloadDelay = nominalIdleUnloadDelay
        case .constrained:
            maxTokens = constrainedMaxTokens
            cacheLimitBytes = constrainedCacheLimitBytes
            idleUnloadDelay = constrainedIdleUnloadDelay
        case .critical:
            maxTokens = criticalMaxTokens
            cacheLimitBytes = criticalCacheLimitBytes
            idleUnloadDelay = criticalIdleUnloadDelay
        }
        return ThermalPowerDecision(
            model: model,
            maxTokens: maxTokens,
            cacheLimitBytes: cacheLimitBytes,
            idleUnloadDelay: idleUnloadDelay,
            droppedToSmallModel: model == .qwen0_5B && conditions.requestedModel == .qwen1_5B,
            shortenedReplies: maxTokens < nominalMaxTokens
        )
    }

    static func liveConditions(
        requestedModel: ModelChoice,
        ready0_5B: Bool,
        ready1_5B: Bool,
        processInfo: ProcessInfo = .processInfo
    ) -> ThermalPowerConditions {
        ThermalPowerConditions(
            thermalState: processInfo.thermalState,
            isLowPowerMode: processInfo.isLowPowerModeEnabled,
            requestedModel: requestedModel,
            ready0_5B: ready0_5B,
            ready1_5B: ready1_5B
        )
    }

    private enum Pressure {
        case nominal
        case constrained
        case critical
    }

    private static func pressureLevel(_ conditions: ThermalPowerConditions) -> Pressure {
        if conditions.thermalState == .critical {
            return .critical
        }
        if conditions.thermalState == .serious || conditions.isLowPowerMode {
            return .constrained
        }
        return .nominal
    }

    private static func preferredModel(
        conditions: ThermalPowerConditions,
        pressure: Pressure
    ) -> ModelChoice {
        if conditions.requestedModel == .qwen0_5B {
            return .qwen0_5B
        }
        switch pressure {
        case .nominal:
            return conditions.requestedModel
        case .constrained, .critical:
            if conditions.ready0_5B {
                return .qwen0_5B
            }
            return conditions.requestedModel
        }
    }
}
