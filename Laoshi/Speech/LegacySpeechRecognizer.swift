import AVFoundation
import Foundation
import os
import Speech

/// iOS 18–25 on-device Mandarin recognition with gapless restarts.
final class LegacySpeechRecognizer: RecognitionStreaming, @unchecked Sendable {
    private let localeIdentifier: String
    private let frames: AsyncStream<AudioFrame>
    private let lock = NSLock()
    private var continuation: AsyncStream<RecognitionEvent>.Continuation?
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var consumeTask: Task<Void, Never>?
    private var restartTask: Task<Void, Never>?
    private var running = false
    private let restartAfter: Duration
    private let logger = Logger(subsystem: "com.example.laoshi", category: "speech")
    private let converter = SpeechAudioConverter()

    init(
        localeIdentifier: String,
        frames: AsyncStream<AudioFrame>,
        restartAfter: Duration = .seconds(45)
    ) {
        self.localeIdentifier = localeIdentifier
        self.frames = frames
        self.restartAfter = restartAfter
    }

    func events() -> AsyncStream<RecognitionEvent> {
        AsyncStream { continuation in
            lock.lock()
            self.continuation = continuation
            lock.unlock()
            continuation.onTermination = { [weak self] _ in
                self?.stop()
            }
        }
    }

    func start() async throws {
        if running { return }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier)),
              recognizer.isAvailable
        else {
            throw SpeechPermissionError.recognizerUnavailable
        }
        guard recognizer.supportsOnDeviceRecognition else {
            throw SpeechPermissionError.onDeviceUnavailable
        }
        self.recognizer = recognizer
        running = true
        try beginRequest()
        consumeTask = Task { [weak self] in
            guard let self else { return }
            for await frame in self.frames {
                if Task.isCancelled { break }
                self.append(frame)
            }
        }
        scheduleRestart()
    }

    func stop() {
        running = false
        consumeTask?.cancel()
        consumeTask = nil
        restartTask?.cancel()
        restartTask = nil
        task?.cancel()
        task = nil
        request?.endAudio()
        request = nil
        lock.lock()
        continuation?.finish()
        continuation = nil
        lock.unlock()
    }

    private func beginRequest() throws {
        guard let recognizer else {
            throw SpeechPermissionError.recognizerUnavailable
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = true
        request.addsPunctuation = true
        self.request = request

        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }
            if let result {
                let text = result.bestTranscription.formattedString
                if result.isFinal {
                    self.emit(.finalized(text))
                } else {
                    self.emit(.partial(text))
                }
            }
            if error != nil, self.running {
                self.emit(.restarted)
                try? self.restartNow()
            }
        }
    }

    private func append(_ frame: AudioFrame) {
        guard let buffer = frame.makePCMBuffer() else { return }
        guard let converted = converter.convert(
            buffer,
            to: SpeechAudioConverter.legacyRecognitionFormat
        ) else {
            logger.error(
                "Dropped mic buffer that could not convert from \(SpeechAudioConverter.describe(buffer.format), privacy: .public)"
            )
            return
        }
        lock.lock()
        let request = self.request
        lock.unlock()
        request?.append(converted)
    }

    private func scheduleRestart() {
        restartTask?.cancel()
        let delay = restartAfter
        restartTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard let self, !Task.isCancelled, self.running else { return }
            self.emit(.restarted)
            try? self.restartNow()
            self.scheduleRestart()
        }
    }

    private func restartNow() throws {
        let oldTask = task
        let oldRequest = request
        try beginRequest()
        oldRequest?.endAudio()
        oldTask?.cancel()
    }

    private func emit(_ event: RecognitionEvent) {
        lock.lock()
        let continuation = self.continuation
        lock.unlock()
        continuation?.yield(event)
    }
}
