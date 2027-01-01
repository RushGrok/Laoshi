import AVFoundation
import Foundation
import os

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
    private let logger = Logger(subsystem: "com.example.laoshi", category: "speech")
    private var running = false
    private var tapInstalled = false
    private var recovering = false
    private var idle = false
    private var tapBufferSize: AVAudioFrameCount = 2048
    private var tapFormat: AVAudioFormat?
    private var observers: [NSObjectProtocol] = []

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

        try installTapFromCurrentFormatLocked()
        observeAudioChangesLocked()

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
        do {
            try installTapFromCurrentFormatLocked()
        } catch {
            logger.error(
                "Could not reinstall mic tap: \(error.localizedDescription, privacy: .public)"
            )
        }
    }

    private func installTapFromCurrentFormatLocked() throws {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw SharedAudioEngineError.engineFailed
        }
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
        tapFormat = format
        logger.info(
            "Mic tap format \(SpeechAudioConverter.describe(format), privacy: .public) buffer=\(bufferSize, privacy: .public)"
        )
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
        tapFormat = nil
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

    private func observeAudioChangesLocked() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers.append(
            center.addObserver(
                forName: .AVAudioEngineConfigurationChange,
                object: engine,
                queue: nil
            ) { [weak self] _ in
                guard let owner = self else { return }
                owner.queue.async { [weak owner] in
                    owner?.recoverFromAudioChangeLocked(reason: "engineConfiguration")
                }
            }
        )
        observers.append(
            center.addObserver(
                forName: AVAudioSession.routeChangeNotification,
                object: AVAudioSession.sharedInstance(),
                queue: nil
            ) { [weak self] notification in
                let reasonValue = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
                guard let owner = self else { return }
                owner.queue.async { [weak owner] in
                    owner?.handleRouteChangeLocked(reasonValue: reasonValue)
                }
            }
        )
    }

    private func handleRouteChangeLocked(reasonValue: UInt?) {
        guard running else { return }
        guard let reasonValue,
              let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue)
        else {
            recoverFromAudioChangeLocked(reason: "route")
            return
        }
        guard AudioRouteRecovery.shouldRecover(for: reason) else { return }
        recoverFromAudioChangeLocked(reason: "route-\(reason.rawValue)")
    }

    /// TTS, barge-in, idle tap-size changes, and headphone plug/unplug can change
    /// the hardware format or stop the engine. Rebuild the tap and keep listening.
    private func recoverFromAudioChangeLocked(reason: String) {
        guard running, !recovering else { return }
        recovering = true
        defer { recovering = false }
        logger.info("Recovering shared audio engine after \(reason, privacy: .public)")
        do {
            try configureSession()
            #if !targetEnvironment(simulator)
            try enableVoiceProcessing()
            #endif
            let current = engine.inputNode.outputFormat(forBus: 0)
            if AudioRouteRecovery.tapFormatChanged(previous: tapFormat, current: current)
                || !tapInstalled
                || !engine.isRunning
            {
                try installTapFromCurrentFormatLocked()
            }
            if !engine.isRunning {
                engine.prepare()
                try engine.start()
            }
            running = true
        } catch {
            logger.error(
                "Audio engine recovery failed: \(error.localizedDescription, privacy: .public)"
            )
        }
    }
}
