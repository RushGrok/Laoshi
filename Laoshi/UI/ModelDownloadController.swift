import Foundation
import Observation

@MainActor
@Observable
final class ModelDownloadController {
    var chosenModel: ModelChoice {
        didSet { defaults.set(chosenModel.rawValue, forKey: Keys.chosenModel) }
    }

    /// Model the runtime should load. May differ from `chosenModel` after a fallback.
    var activeModel: ModelChoice?
    var states: [ModelChoice: ModelInstallState] = [:]
    var progress = ModelDownloadProgress(bytesCompleted: 0, bytesTotal: 0, bytesPerSecond: 0, estimatedSecondsRemaining: nil)
    var errorMessage: String?
    var isPreparing = false
    var spokenWaitLine = false

    let recommendsSmallModel: Bool
    let locator: DownloadedModelLocator

    private let manager: ModelDownloadManager
    private let defaults: UserDefaults
    private let speaker: any SpeechPlaying

    init(
        manager: ModelDownloadManager,
        locator: DownloadedModelLocator,
        defaults: UserDefaults = .standard,
        speaker: any SpeechPlaying = TutorSpeechSynthesizer(),
        recommendsSmallModel: Bool = DeviceMemory.isFourGigabyteClass
    ) {
        self.manager = manager
        self.locator = locator
        self.defaults = defaults
        self.speaker = speaker
        self.recommendsSmallModel = recommendsSmallModel
        if let raw = defaults.string(forKey: Keys.chosenModel), let stored = ModelChoice(rawValue: raw) {
            chosenModel = stored
        } else if recommendsSmallModel {
            chosenModel = .qwen0_5B
        } else {
            chosenModel = .default
        }
    }

    static func makeDefault() throws -> ModelDownloadController {
        let storage = try ModelStorage.applicationSupport()
        let manager = ModelDownloadManager(storage: storage)
        let locator = DownloadedModelLocator(storage: storage)
        return ModelDownloadController(manager: manager, locator: locator)
    }

    var isReadyForConversation: Bool {
        activeModel != nil
    }

    func refresh() async {
        for choice in ModelChoice.allCases {
            states[choice] = await manager.state(for: choice)
        }
        activeModel = await resolveActiveModel()
    }

    func prepareChosenModel() async {
        guard !isPreparing else { return }
        isPreparing = true
        errorMessage = nil
        await refresh()

        if await locator.isReady(chosenModel) {
            activeModel = chosenModel
            states[chosenModel] = .ready
            isPreparing = false
            return
        }

        // If the chosen model is missing but the other one is already verified, keep talking on that model.
        if let fallback = await resolveActiveModel() {
            activeModel = fallback
        }

        Task { await speakWaitLineIfNeeded() }
        states[chosenModel] = .downloading
        do {
            _ = try await manager.prepare(chosenModel) { [weak self] progress in
                Task { @MainActor in
                    self?.progress = progress
                    self?.states[self?.chosenModel ?? .default] = .downloading
                }
            }
            states[chosenModel] = .ready
            activeModel = chosenModel
            errorMessage = nil
        } catch {
            states[chosenModel] = .failed
            errorMessage = ModelDownloadError.from(error).errorDescription ?? error.localizedDescription
            activeModel = await resolveActiveModel()
        }
        isPreparing = false
        await refresh()
    }

    func choose(_ choice: ModelChoice) async {
        chosenModel = choice
        await prepareChosenModel()
    }

    func delete(_ choice: ModelChoice) async {
        do {
            try await manager.delete(choice)
            if activeModel == choice {
                activeModel = nil
            }
            await refresh()
            if chosenModel == choice {
                await prepareChosenModel()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func state(for choice: ModelChoice) -> ModelInstallState {
        states[choice] ?? .notDownloaded
    }

    private func resolveActiveModel() async -> ModelChoice? {
        if await locator.isReady(chosenModel) {
            return chosenModel
        }
        for choice in ModelChoice.allCases where choice != chosenModel {
            if await locator.isReady(choice) {
                return choice
            }
        }
        return nil
    }

    private func speakWaitLineIfNeeded() async {
        guard !spokenWaitLine else { return }
        spokenWaitLine = true
        await speaker.speak(
            [
                SpokenSegment(language: .chinese, text: "请稍等，我正在准备课程。"),
                SpokenSegment(language: .english, text: "Please wait a moment. I am getting the lesson ready.")
            ],
            chineseVoice: .mainland,
            rate: 0.45
        )
    }

    private enum Keys {
        static let chosenModel = "laoshi.chosenModel"
    }
}
