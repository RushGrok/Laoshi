import AVFoundation
import Foundation

enum SharedAudioEngineError: Error, Equatable {
    case microphoneDenied
    case engineFailed
}

/// One `AVAudioEngine` mic session for recognition, barge-in, and later pitch tracking.
@MainActor
final class SharedAudioEngine {
    let hub = AudioFrameHub()

    private let engine = AVAudioEngine()
    private var running = false
    private var tapInstalled = false

    var isRunning: Bool { running }

    /// Subscribe to raw input frames. Safe to call before or after `start()`.
    func buffers() -> AsyncStream<AudioFrame> {
        hub.subscribe()
    }

    func start() throws {
        if running { return }
        try configureSession()
        try enableVoiceProcessing()

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw SharedAudioEngineError.engineFailed
        }

        if tapInstalled {
            input.removeTap(onBus: 0)
            tapInstalled = false
        }

        let hub = self.hub
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { @Sendable buffer, _ in
            guard let frame = AudioFrame(copying: buffer) else { return }
            hub.broadcast(frame)
        }
        tapInstalled = true

        engine.prepare()
        do {
            try engine.start()
        } catch {
            stop()
            throw SharedAudioEngineError.engineFailed
        }
        running = true
    }

    func stop() {
        if tapInstalled {
            engine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        if engine.isRunning {
            engine.stop()
        }
        running = false
    }

    private func configureSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(
            .playAndRecord,
            mode: .voiceChat,
            options: [.defaultToSpeaker, .allowBluetoothHFP, .duckOthers]
        )
        try session.setActive(true, options: .notifyOthersOnDeactivation)
    }

    private func enableVoiceProcessing() throws {
        let input = engine.inputNode
        if !input.isVoiceProcessingEnabled {
            try input.setVoiceProcessingEnabled(true)
        }
        // Keep AGC on for conversation, but leave pitch usable for sprint 8.
        input.isVoiceProcessingAGCEnabled = true
        input.isVoiceProcessingBypassed = false
    }
}
