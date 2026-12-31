import Foundation
import Observation

@MainActor
@Observable
final class HomeSession {
    enum Phase: Equatable {
        case checking
        case needsDownload
        case downloading
        case loading
        case ready
        case failed
    }

    var phase: Phase = .checking
    var downloadProgress = ModelDownloadProgress(
        phase: .checkingStorage,
        bytesCompleted: 0,
        bytesTotal: ModelChoice.default.approximateByteCount,
        bytesPerSecond: 0,
        estimatedSecondsRemaining: nil
    )
    var loadProgress = ModelLoadProgress(phase: .loadingWeights, fractionCompleted: 0)
    var statusText = "Checking the model…"
    var errorMessage: String?
    var recognizedText = ""
    var isListening = false
    var isGenerating = false
    var isSpeaking = false
    var lastAnswerRaw = ""
    var metrics: GenerationMetrics?
    var installedModels: [InstalledModelInfo] = []
    var totalModelBytes: Int64 = 0

    let tutor: TutorEngine
    let settings: AppSettings

    private let runtime: any ModelRuntime
    private let speech: OnDeviceSpeechService
    private var downloadManager: ModelDownloadManager?
    private var prepareTask: Task<Void, Never>?

    init(
        tutor: TutorEngine,
        settings: AppSettings,
        runtime: any ModelRuntime = ModelRuntimeFactory.make(),
        speech: OnDeviceSpeechService = OnDeviceSpeechService()
    ) {
        self.tutor = tutor
        self.settings = settings
        self.runtime = runtime
        self.speech = speech
        self.speech.speechRate = settings.speechRate
        self.speech.onSpeakingChanged = { [weak self] speaking in
            self?.isSpeaking = speaking
        }
    }

    func start() async {
        await refreshStorageInfo()
        await prepareSelectedModel()
    }

    func retry() async {
        errorMessage = nil
        await prepareSelectedModel()
    }

    func prepareSelectedModel() async {
        prepareTask?.cancel()
        let task = Task { await self.performPrepare() }
        prepareTask = task
        await task.value
    }

    func selectModel(_ model: ModelChoice) async {
        guard model != settings.selectedModel || phase != .ready else { return }
        speech.stopSpeaking()
        await runtime.unload()
        settings.selectedModel = model
        await prepareSelectedModel()
    }

    func setKeepOtherModels(_ keep: Bool) async {
        settings.keepOtherModels = keep
        await downloadManager?.setKeepOtherModels(keep)
        if !keep {
            await prepareSelectedModel()
        } else {
            await refreshStorageInfo()
        }
    }

    func offloadSelectedModel() async {
        speech.stopSpeaking()
        await runtime.unload()
        do {
            let manager = try manager()
            try await manager.offload(settings.selectedModel)
            lastAnswerRaw = ""
            metrics = nil
            tutor.greet()
            phase = .needsDownload
            statusText = "The model was removed from this phone."
            errorMessage = nil
            await refreshStorageInfo()
            await prepareSelectedModel()
        } catch {
            errorMessage = error.localizedDescription
            phase = .failed
        }
    }

    func offloadAllModels() async {
        speech.stopSpeaking()
        await runtime.unload()
        do {
            let manager = try manager()
            try await manager.offloadAll()
            lastAnswerRaw = ""
            metrics = nil
            tutor.greet()
            phase = .needsDownload
            statusText = "Downloaded models were removed from this phone."
            errorMessage = nil
            await refreshStorageInfo()
            await prepareSelectedModel()
        } catch {
            errorMessage = error.localizedDescription
            phase = .failed
        }
    }

    func beginTalking() async {
        guard phase == .ready else { return }
        errorMessage = nil
        recognizedText = ""
        isListening = true
        do {
            try await speech.startPushToTalk(language: settings.listenLanguage) { [weak self] partial in
                self?.recognizedText = partial
            }
        } catch {
            isListening = false
            errorMessage = error.localizedDescription
        }
    }

    func endTalking() async {
        guard isListening else { return }
        isListening = false
        do {
            recognizedText = try await speech.finishPushToTalk()
        } catch {
            if recognizedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                errorMessage = error.localizedDescription
            }
        }
    }

    func sendRecognizedText() async {
        let utterance = recognizedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !utterance.isEmpty else { return }
        await ask(utterance)
    }

    func ask(_ utterance: String) async {
        let trimmed = utterance.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard !isGenerating else { return }

        tutor.handleSpeech(trimmed)
        recognizedText = trimmed

        guard LLMRuntimeAvailability.isSupported else {
            errorMessage = LLMRuntimeAvailability.unsupportedMessage
            return
        }
        guard phase == .ready else {
            errorMessage = "Wait until the model is ready, then ask again."
            return
        }

        isGenerating = true
        errorMessage = nil
        lastAnswerRaw = ""
        metrics = nil
        statusText = "Teacher Colton is thinking…"

        do {
            let result = try await runtime.generate(GenerationRequest.tutor(userPrompt: trimmed)) { [weak self] chunk in
                Task { @MainActor in
                    self?.lastAnswerRaw += chunk
                    self?.applyAnswer(self?.lastAnswerRaw ?? "")
                }
            }
            if lastAnswerRaw.isEmpty {
                lastAnswerRaw = result.text
            }
            applyAnswer(lastAnswerRaw)
            metrics = result.metrics
            statusText = "Ready."
            speakLastAnswer()
        } catch {
            errorMessage = error.localizedDescription
            statusText = "Stopped."
        }

        isGenerating = false
    }

    func speakLastAnswer() {
        let text = lastAnswerRaw.isEmpty ? [tutor.hanzi, tutor.english].filter { !$0.isEmpty }.joined(separator: "\n") : lastAnswerRaw
        guard !text.isEmpty else { return }
        speech.speechRate = settings.speechRate
        speech.speakTutorReply(text)
    }

    func stopSpeaking() {
        speech.stopSpeaking()
    }

    func applySpeechRate(_ rate: Float) {
        settings.speechRate = rate
        speech.speechRate = rate
    }

    private func performPrepare() async {
        errorMessage = nil
        phase = .checking
        statusText = "Checking the model…"

        do {
            let manager = try manager()
            await manager.setKeepOtherModels(settings.keepOtherModels)

            if await manager.isInstalled(settings.selectedModel) {
                statusText = "Model is already on this phone."
            } else {
                phase = .needsDownload
            }

            phase = .downloading
            let directory = try await manager.prepare(settings.selectedModel) { [weak self] progress in
                Task { @MainActor in
                    self?.downloadProgress = progress
                    self?.statusText = progress.statusText
                    if progress.phase == .downloading || progress.phase == .fetchingFileList || progress.phase == .checkingStorage {
                        self?.phase = .downloading
                    }
                }
            }

            await refreshStorageInfo()

            guard LLMRuntimeAvailability.isSupported else {
                phase = .ready
                statusText = LLMRuntimeAvailability.unsupportedMessage
                return
            }

            phase = .loading
            statusText = "Loading Teacher Colton…"
            _ = try await runtime.load(model: settings.selectedModel, from: directory) { [weak self] progress in
                Task { @MainActor in
                    self?.loadProgress = progress
                    self?.statusText = "Loading weights \(progress.percentText)"
                }
            }
            phase = .ready
            statusText = "Hold the mic and ask Teacher Colton."
        } catch is CancellationError {
            phase = .failed
            errorMessage = ModelDownloadError.cancelled.errorDescription
        } catch {
            phase = .failed
            errorMessage = ModelDownloadError.from(error).errorDescription ?? error.localizedDescription
            statusText = "Could not prepare the model."
        }
    }

    private func applyAnswer(_ text: String) {
        let parsed = TutorReplyParser.parse(text)
        tutor.hanzi = parsed.hanzi
        tutor.pinyin = parsed.pinyin
        tutor.english = parsed.english.isEmpty ? parsed.raw : parsed.english
    }

    private func manager() throws -> ModelDownloadManager {
        if let downloadManager {
            return downloadManager
        }
        let created = try ModelDownloadManager.makeDefault(keepOtherModels: settings.keepOtherModels)
        downloadManager = created
        return created
    }

    private func refreshStorageInfo() async {
        guard let manager = try? manager() else { return }
        installedModels = await manager.installedModels()
        totalModelBytes = await manager.totalByteCount()
    }
}
