import AVFoundation
import Foundation

enum SharedAudioEngineError: Error, Equatable {
    case microphoneDenied
    case engineFailed
}

/// One `AVAudioEngine` mic session for recognition, barge-in, and later pitch tracking.
/// Start/stop run off the main thread so Core Audio cannot deadlock the UI.
final class SharedAudioEngine: @unchecked Sendable {
    let hub = AudioFrameHub()

    private let queue = DispatchQueue(label: "laoshi.audio.engine")
    private let engine = AVAudioEngine()
    private var running = false
    private var tapInstalled = false
    private var idle = false
    private var tapBufferSize: AVAudioFrameCount = 2048

    var isRunning: Bool {
        queue.sync { running }
    }

    /// Subscribe to raw input frames. Safe to call before or after `start()`.
    func buffers() -> AsyncStream<AudioFrame> {
        hub.subscribe()
    }

    func start() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    try self.startLocked()
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func stop() {
        queue.async {
            self.stopLocked()
        }
    }

    /// Larger tap buffers when nobody has spoken for a while. Listening stays on.
    func setIdle(_ idle: Bool) {
        queue.async {
            guard self.idle != idle else { return }
            self.idle = idle
            self.tapBufferSize = idle ? 4096 : 2048
            if self.running {
                self.reinstallTapLocked()
            }
        }
    }

    private func startLocked() throws {
        if running { return }
        try configureSession()
        #if !targetEnvironment(simulator)
        try enableVoiceProcessing()
        #endif

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw SharedAudioEngineError.engineFailed
        }

        installTapLocked(on: input, format: format)

        engine.prepare()
        do {
            try engine.start()
        } catch {
            stopLocked()
            throw SharedAudioEngineError.engineFailed
        }
        running = true
    }

    private func reinstallTapLocked() {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return }
        installTapLocked(on: input, format: format)
    }

    private func installTapLocked(on input: AVAudioInputNode, format: AVAudioFormat) {
        if tapInstalled {
            input.removeTap(onBus: 0)
            tapInstalled = false
        }
        let hub = self.hub
        let bufferSize = tapBufferSize
        input.installTap(onBus: 0, bufferSize: bufferSize, format: format) { @Sendable buffer, _ in
            guard let frame = AudioFrame(copying: buffer) else { return }
            hub.broadcast(frame)
        }
        tapInstalled = true
    }

    private func stopLocked() {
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
        input.isVoiceProcessingAGCEnabled = true
        input.isVoiceProcessingBypassed = false
    }
}
