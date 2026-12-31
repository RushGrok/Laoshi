import Foundation
import Observation

@MainActor
@Observable
final class AppSettings {
    var selectedModel: ModelChoice {
        didSet { defaults.set(selectedModel.rawValue, forKey: Keys.selectedModel) }
    }

    var keepOtherModels: Bool {
        didSet { defaults.set(keepOtherModels, forKey: Keys.keepOtherModels) }
    }

    /// AVSpeechUtterance rate. Default is slower than the system default so learners can follow.
    var speechRate: Float {
        didSet { defaults.set(speechRate, forKey: Keys.speechRate) }
    }

    var listenLanguage: SpeechLanguage {
        didSet { defaults.set(listenLanguage.rawValue, forKey: Keys.listenLanguage) }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let raw = defaults.string(forKey: Keys.selectedModel),
           let model = ModelChoice(rawValue: raw)
        {
            selectedModel = model
        } else {
            selectedModel = .default
        }
        keepOtherModels = defaults.bool(forKey: Keys.keepOtherModels)
        if defaults.object(forKey: Keys.speechRate) != nil {
            speechRate = defaults.float(forKey: Keys.speechRate)
        } else {
            speechRate = 0.42
        }
        if let raw = defaults.string(forKey: Keys.listenLanguage),
           let language = SpeechLanguage(rawValue: raw)
        {
            listenLanguage = language
        } else {
            listenLanguage = .mandarin
        }
    }

    private enum Keys {
        static let selectedModel = "laoshi.selectedModel"
        static let keepOtherModels = "laoshi.keepOtherModels"
        static let speechRate = "laoshi.speechRate"
        static let listenLanguage = "laoshi.listenLanguage"
    }
}
