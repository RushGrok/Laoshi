import AVFoundation
import Foundation
import os
import Speech

/// iOS 26+ on-device recognition via SpeechAnalyzer / SpeechTranscriber.
@available(iOS 26, *)
final class AnalyzerSpeechRecognizer: RecognitionStreaming, @unchecked Sendable {
    private let localeIdentifier: String
    private let frames: AsyncStream<AudioFrame>
    private let lock = NSLock()
    private let logger = Logger(subsystem: "com.example.laoshi", category: "speech")
    private var continuation: AsyncStream<RecognitionEvent>.Continuation?
    private var analyzer: SpeechAnalyzer?
    private var inputContinuation: AsyncStream<AnalyzerInput>.Continuation?
    private var consumeTask: Task<Void, Never>?
    private var resultsTask: Task<Void, Never>?
    private var analyzeTask: Task<Void, Never>?
    private var running = false
    private var finalized = ""
    private var volatile = ""
    private var analyzerFormat: AVAudioFormat?

    init(localeIdentifier: String, frames: AsyncStream<AudioFrame>) {
        self.localeIdentifier = localeIdentifier
        self.frames = frames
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
        guard SpeechTranscriber.isAvailable else {
            throw SpeechPermissionError.recognizerUnavailable
        }
        let locale = Locale(identifier: localeIdentifier)
        guard let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else {
            throw SpeechPermissionError.recognizerUnavailable
        }

        let transcriber = SpeechTranscriber(
            locale: supported,
            transcriptionOptions: [],
            reportingOptions: [.volatileResults],
            attributeOptions: []
        )
        try await installAssetsIfNeeded(for: transcriber)

        guard let analyzerFormat = await SpeechAnalyzer.bestAvailableAudioFormat(
            compatibleWith: [transcriber]
        ) else {
            throw SpeechPermissionError.onDeviceUnavailable
        }
        self.analyzerFormat = analyzerFormat
        logger.info(
            "SpeechAnalyzer format \(SpeechAudioConverter.describe(analyzerFormat), privacy: .public)"
        )

        let analyzer = SpeechAnalyzer(modules: [transcriber])
        self.analyzer = analyzer
        running = true
        finalized = ""
        volatile = ""

        let (inputs, inputContinuation) = AsyncStream<AnalyzerInput>.makeStream()
        self.inputContinuation = inputContinuation

        resultsTask = Task { [weak self] in
            guard let self else { return }
            do {
                for try await result in transcriber.results {
                    self.handle(result)
                }
            } catch {
                if self.running {
                    self.emit(.failed(error.localizedDescription))
                }
            }
        }

        analyzeTask = Task {
            do {
                try await analyzer.start(inputSequence: inputs)
            } catch {
                // Session ended or was cancelled.
            }
        }

        consumeTask = Task { [weak self] in
            guard let self else { return }
            let converter = SpeechAudioConverter()
            for await frame in self.frames {
                if Task.isCancelled { break }
                self.yieldAnalyzerInput(from: frame, converter: converter, format: analyzerFormat)
            }
        }
    }

    func stop() {
        running = false
        consumeTask?.cancel()
        consumeTask = nil
        resultsTask?.cancel()
        resultsTask = nil
        inputContinuation?.finish()
        inputContinuation = nil
        analyzeTask?.cancel()
        analyzeTask = nil
        if let analyzer {
            Task {
                await analyzer.cancelAndFinishNow()
            }
        }
        analyzer = nil
        analyzerFormat = nil
        lock.lock()
        continuation?.finish()
        continuation = nil
        lock.unlock()
    }

    /// Builds an `AnalyzerInput` only from audio already converted to the analyzer format.
    /// Mismatched or unconvertible buffers are dropped so Speech never traps.
    private func yieldAnalyzerInput(
        from frame: AudioFrame,
        converter: SpeechAudioConverter,
        format: AVAudioFormat
    ) {
        guard let buffer = frame.makePCMBuffer() else { return }
        guard let converted = converter.convert(buffer, to: format) else {
            logger.error(
                "Dropped mic buffer that could not convert from \(SpeechAudioConverter.describe(buffer.format), privacy: .public)"
            )
            return
        }
        guard SpeechAudioConverter.matches(converted.format, format) else {
            logger.error(
                "Dropped converted buffer with unexpected format \(SpeechAudioConverter.describe(converted.format), privacy: .public)"
            )
            return
        }
        inputContinuation?.yield(AnalyzerInput(buffer: converted))
    }

    private func handle(_ result: SpeechTranscriber.Result) {
        let text = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
        if result.isFinal {
            if !text.isEmpty {
                finalized = TurnTaking.join(finalized, text)
                emit(.finalized(text))
            }
            volatile = ""
        } else {
            volatile = text
            emit(.partial(TurnTaking.join(finalized, volatile)))
        }
    }

    private func installAssetsIfNeeded(for transcriber: SpeechTranscriber) async throws {
        switch await AssetInventory.status(forModules: [transcriber]) {
        case .installed:
            return
        case .supported:
            if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                try await request.downloadAndInstall()
            }
            guard await AssetInventory.status(forModules: [transcriber]) == .installed else {
                throw SpeechPermissionError.onDeviceUnavailable
            }
        case .downloading:
            throw SpeechPermissionError.onDeviceUnavailable
        case .unsupported:
            throw SpeechPermissionError.recognizerUnavailable
        @unknown default:
            throw SpeechPermissionError.recognizerUnavailable
        }
    }

    private func emit(_ event: RecognitionEvent) {
        lock.lock()
        let continuation = self.continuation
        lock.unlock()
        continuation?.yield(event)
    }
}

enum SpeechRecognizerFactory {
    static func make(
        localeIdentifier: String,
        frames: AsyncStream<AudioFrame>
    ) -> any RecognitionStreaming {
        if #available(iOS 26, *), SpeechTranscriber.isAvailable {
            return AnalyzerSpeechRecognizer(localeIdentifier: localeIdentifier, frames: frames)
        }
        return LegacySpeechRecognizer(localeIdentifier: localeIdentifier, frames: frames)
    }
}
