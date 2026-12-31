import AVFoundation
import Foundation
import Speech

enum SpeechServiceError: Error, LocalizedError, Equatable {
    case microphoneDenied
    case speechDenied
    case recognizerUnavailable
    case onDeviceUnavailable
    case audioEngineFailed
    case emptyResult

    var errorDescription: String? {
        switch self {
        case .microphoneDenied:
            "Microphone access is off. Enable it in Settings so Teacher Colton can hear you."
        case .speechDenied:
            "Speech recognition is off. Enable it in Settings so Laoshi can turn your speech into text."
        case .recognizerUnavailable:
            "Speech recognition is not available for this language on this device."
        case .onDeviceUnavailable:
            "On-device speech recognition is not available for this language. Laoshi does not send audio to a server."
        case .audioEngineFailed:
            "The microphone could not start. Try again."
        case .emptyResult:
            "I did not catch that. Hold the mic and try again."
        }
    }
}

/// Speech playback and a push-to-talk listening session.
protocol SpeechService: AnyObject, Sendable {
    var isSpeaking: Bool { get }
    func speak(_ text: String, voice: ChineseVoice)
    func speakTutorReply(_ text: String)
    func stopSpeaking()
    func startListening() -> AsyncStream<String>
    func stopListening()
}

/// No-op speech stand-in for previews and unit tests.
final class MockSpeechService: SpeechService, Sendable {
    var isSpeaking: Bool { false }

    func speak(_ text: String, voice: ChineseVoice) {
        _ = text
        _ = voice
    }

    func speakTutorReply(_ text: String) {
        _ = text
    }

    func stopSpeaking() {}

    func startListening() -> AsyncStream<String> {
        AsyncStream { continuation in
            continuation.finish()
        }
    }

    func stopListening() {}
}

/// On-device Mandarin / English recognition plus AVSpeechSynthesizer playback.
@MainActor
final class OnDeviceSpeechService: NSObject, AVSpeechSynthesizerDelegate {
    var onSpeakingChanged: ((Bool) -> Void)?

    private let synthesizer = AVSpeechSynthesizer()
    private var audioEngine: AVAudioEngine?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var audioSink: SpeechAudioBufferSink?
    private var latestTranscript = ""
    private var speaking = false

    var speechRate: Float = 0.42

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    var isSpeaking: Bool { speaking }

    func requestPermissions() async -> SpeechServiceError? {
        let mic = await requestMicrophonePermission()
        if !mic { return .microphoneDenied }
        let speech = await requestSpeechPermission()
        if !speech { return .speechDenied }
        return nil
    }

    func speak(_ text: String, voice: ChineseVoice) {
        speakSegments([SpokenSegment(text: text, kind: .chinese)], chineseVoice: voice)
    }

    func speakTutorReply(_ text: String) {
        speakSegments(SpeechTextSplitter.segments(in: text), chineseVoice: .mainland)
    }

    func stopSpeaking() {
        synthesizer.stopSpeaking(at: .immediate)
        setSpeaking(false)
    }

    func startListening() -> AsyncStream<String> {
        AsyncStream { continuation in
            continuation.finish()
        }
    }

    func stopListening() {
        stopRecognition()
    }

    func startPushToTalk(
        language: SpeechLanguage,
        onPartial: @escaping @MainActor (String) -> Void
    ) async throws {
        stopSpeaking()
        stopRecognition()

        if let permissionError = await requestPermissions() {
            throw permissionError
        }

        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: language.localeIdentifier)),
              recognizer.isAvailable
        else {
            throw SpeechServiceError.recognizerUnavailable
        }
        guard recognizer.supportsOnDeviceRecognition else {
            throw SpeechServiceError.onDeviceUnavailable
        }

        try configureSessionForRecording()

        let engine = AVAudioEngine()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = true

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw SpeechServiceError.audioEngineFailed
        }
        // The tap runs on the audio thread. Speech request types are not Sendable,
        // so buffer appends go through a lock-protected sink instead of capturing the request.
        let sink = SpeechAudioBufferSink(request)
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { @Sendable buffer, _ in
            sink.append(buffer)
        }

        latestTranscript = ""
        recognitionTask = recognizer.recognitionTask(with: request) { @Sendable [weak self] result, error in
            let transcript = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal == true
            let failed = error != nil
            Task { @MainActor in
                guard let self else { return }
                if let transcript {
                    self.latestTranscript = transcript
                    onPartial(transcript)
                }
                if failed || isFinal {
                    self.stopRecognition()
                }
            }
        }

        engine.prepare()
        do {
            try engine.start()
        } catch {
            stopRecognition()
            throw SpeechServiceError.audioEngineFailed
        }

        audioEngine = engine
        recognitionRequest = request
        audioSink = sink
    }

    func finishPushToTalk() async throws -> String {
        recognitionRequest?.endAudio()
        audioEngine?.stop()
        audioEngine?.inputNode.removeTap(onBus: 0)

        // Give the recognizer a brief moment to publish the final transcript.
        try await Task.sleep(for: .milliseconds(350))
        let transcript = latestTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        stopRecognition()
        if transcript.isEmpty {
            throw SpeechServiceError.emptyResult
        }
        return transcript
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        Task { @MainActor in
            self.setSpeaking(true)
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            if !self.synthesizer.isSpeaking {
                self.setSpeaking(false)
            }
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in
            self.setSpeaking(false)
        }
    }

    private func speakSegments(_ segments: [SpokenSegment], chineseVoice: ChineseVoice) {
        stopSpeaking()
        guard !segments.isEmpty else { return }

        try? configureSessionForPlayback()

        for segment in segments {
            let utterance = AVSpeechUtterance(string: segment.text)
            utterance.rate = speechRate
            utterance.pitchMultiplier = 1.0
            utterance.preUtteranceDelay = 0.05
            switch segment.kind {
            case .chinese:
                utterance.voice = AVSpeechSynthesisVoice(language: chineseVoice.rawValue)
                    ?? AVSpeechSynthesisVoice(language: "zh-CN")
            case .english:
                utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
            }
            synthesizer.speak(utterance)
        }
        setSpeaking(true)
    }

    private func stopRecognition() {
        recognitionTask?.cancel()
        recognitionTask = nil
        audioSink?.invalidate()
        audioSink = nil
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        if let audioEngine {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }
        audioEngine = nil
    }

    private func setSpeaking(_ value: Bool) {
        speaking = value
        onSpeakingChanged?(value)
    }

    private func configureSessionForRecording() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .spokenAudio, options: [.defaultToSpeaker, .duckOthers])
        try session.setActive(true, options: .notifyOthersOnDeactivation)
    }

    private func configureSessionForPlayback() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try session.setActive(true, options: .notifyOthersOnDeactivation)
    }

    private func requestMicrophonePermission() async -> Bool {
        await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { @Sendable granted in
                continuation.resume(returning: granted)
            }
        }
    }

    private func requestSpeechPermission() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { @Sendable status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }
}

/// Forwards microphone buffers to a speech request from the audio tap thread.
/// `SFSpeechAudioBufferRecognitionRequest` is not Sendable; this sink is the
/// only object the tap closure captures.
private final class SpeechAudioBufferSink: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?

    init(_ request: SFSpeechAudioBufferRecognitionRequest) {
        self.request = request
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        request?.append(buffer)
        lock.unlock()
    }

    func invalidate() {
        lock.lock()
        request = nil
        lock.unlock()
    }
}
