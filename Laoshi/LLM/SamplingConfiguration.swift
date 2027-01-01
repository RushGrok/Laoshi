import Foundation

/// Conservative tutoring sampling. Kept as a value type so tests can lock the defaults
/// without loading a model.
struct SamplingConfiguration: Equatable, Sendable {
    var temperature: Float
    var topP: Float
    var maxTokens: Int
    var repetitionPenalty: Float
    var repetitionContextSize: Int

    /// Default on-device tutoring settings.
    static let tutoring = SamplingConfiguration(
        temperature: 0.65,
        topP: 0.9,
        maxTokens: ThermalPowerPolicy.nominalMaxTokens,
        repetitionPenalty: 1.05,
        repetitionContextSize: 64
    )

    init(
        temperature: Float = 0.65,
        topP: Float = 0.9,
        maxTokens: Int = ThermalPowerPolicy.nominalMaxTokens,
        repetitionPenalty: Float = 1.05,
        repetitionContextSize: Int = 64
    ) {
        self.temperature = temperature
        self.topP = topP
        self.maxTokens = maxTokens
        self.repetitionPenalty = repetitionPenalty
        self.repetitionContextSize = repetitionContextSize
    }

    /// Caps that keep generation inside the tutor reply format.
    func clamped() -> SamplingConfiguration {
        SamplingConfiguration(
            temperature: min(max(temperature, 0), 2),
            topP: min(max(topP, 0), 1),
            maxTokens: max(1, maxTokens),
            repetitionPenalty: max(1, repetitionPenalty),
            repetitionContextSize: max(0, repetitionContextSize)
        )
    }
}
