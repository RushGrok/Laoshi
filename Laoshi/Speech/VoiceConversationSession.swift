import AVFoundation
import Foundation
import Observation

/// Hands-free spoken conversation. Voice is primary; the transcript stays secondary.
@MainActor
@Observable
final class VoiceConversationSession {
    private(set) var phase: ConversationPhase = .idle
    private(set) var lastHeard = ""
    private(set) var permissionMessage: String?

    let tutor: TutorEngine
    private let audio: SharedAudioEngine
    private let player: any SpeechPlaying
    private var recognizer: (any RecognitionStreaming)?
    private var turnTaking: TurnTaking
    private var recognitionTask: Task<Void, Never>?
    private var chunkTask: Task<Void, Never>?
    private var silenceTask: Task<Void, Never>?
    private var speakTask: Task<Void, Never>?
    private var interruptionObserver: NSObjectProtocol?
    private var spokenChunkIndexes: Set<Int> = []
    private var started = false
    private var paused = false
    private var greetingSpoken = false
    private var lifecycleBusy = false
    private var speechStartedAt: ContinuousClock.Instant?
    private var lastEngagedAt: ContinuousClock.Instant = .now
    private var audioIdle = false
    var onRuntimeActivity: (@MainActor () -> Void)?

    var chineseVoice: ChineseVoice
    var speakGreetingOnStart: Bool
    /// When false, tests drive recognition with `ingest` and skip the mic.
    var usesLiveAudio: Bool

    init(
        tutor: TutorEngine,
        audio: SharedAudioEngine = SharedAudioEngine(),
        player: any SpeechPlaying = TutorSpeechSynthesizer(),
        recognizer: (any RecognitionStreaming)? = nil,
        chineseVoice: ChineseVoice = .mainland,
        silenceTimeout: Duration = .milliseconds(900),
        speakGreetingOnStart: Bool = true,
        usesLiveAudio: Bool = true
    ) {
        self.tutor = tutor
        self.audio = audio
        self.player = player
        self.recognizer = recognizer
        self.chineseVoice = chineseVoice
        self.turnTaking = TurnTaking(silenceTimeout: silenceTimeout)
        self.speakGreetingOnStart = speakGreetingOnStart
        self.usesLiveAudio = usesLiveAudio
    }

    /// Shared mic frames for a later PitchTracker. Does not open a second session.
    func pitchBuffers() -> AsyncStream<AudioFrame> {
        audio.buffers()
    }

    func start() async {
        guard !started else {
            await resume()
            return
        }
        started = true
        subscribeToChunks()
        if usesLiveAudio {
            observeInterruptions()
        }
        await resume()
        if speakGreetingOnStart, !greetingSpoken {
            greetingSpoken = true
            await speakGreeting()
        }
    }

    func pause() {
        paused = true
        phase = .paused
        recognitionTask?.cancel()
        recognitionTask = nil
        silenceTask?.cancel()
        silenceTask = nil
        recognizer?.stop()
        player.stopSpeaking()
        tutor.stopGeneration()
        audio.stop()
        turnTaking.reset()
    }

    func resume() async {
        guard !lifecycleBusy else { return }
        lifecycleBusy = true
        defer { lifecycleBusy = false }

        paused = false
        if !usesLiveAudio {
            phase = .listening
            return
        }

        if let permissionError = await SpeechPermissions.request() {
            permissionMessage = permissionError.errorDescription
            phase = .idle
            return
        }
        permissionMessage = nil

        #if targetEnvironment(simulator)
        // Simulator Core Audio can abort while starting a play-and-record engine.
        // Keep the transcript and typed chat usable; voice needs a real device.
        permissionMessage = "Voice listening needs a real iPhone or iPad. You can still type."
        phase = .listening
        #else
        do {
            try await audio.start()
        } catch {
            permissionMessage = "The microphone could not start."
            phase = .idle
            return
        }

        if recognizer == nil {
            recognizer = SpeechRecognizerFactory.make(
                localeIdentifier: chineseVoice.rawValue,
                frames: audio.buffers()
            )
        }

        do {
            try await recognizer?.start()
        } catch {
            permissionMessage = (error as? LocalizedError)?.errorDescription
                ?? "On-device speech recognition could not start."
            phase = .listening
            startSilenceTicker()
            return
        }

        listenForRecognition()
        startSilenceTicker()
        lastEngagedAt = .now
        setAudioIdle(false)
        phase = player.isSpeaking ? .speaking : .listening
        #endif
    }

    func stop() {
        pause()
        started = false
        chunkTask?.cancel()
        chunkTask = nil
        speakTask?.cancel()
        speakTask = nil
        if let interruptionObserver {
            NotificationCenter.default.removeObserver(interruptionObserver)
            self.interruptionObserver = nil
        }
        phase = .idle
    }

    /// Test and typed-input entry. Does not re-run AttentionGate.
    func handleRecognizedUtterance(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        lastHeard = trimmed
        noteEngagement()

        if phase == .speaking || phase == .generating || tutor.isGenerating || player.isSpeaking {
            if BargeIn.isFillerOnly(trimmed) {
                return
            }
            bargeIn()
        }

        spokenChunkIndexes.removeAll()
        phase = .generating
        let outcome = await tutor.handleLearnerUtterance(trimmed)
        switch outcome {
        case .ignored, .skipped:
            phase = paused ? .paused : .listening
        case .cancelled:
            phase = paused ? .paused : .listening
        case .completed(let result):
            if let review = tutor.lastReviewUtterance, !review.spokenSegments.isEmpty {
                await speakOrderedSegments(review.spokenSegments)
            } else {
                await speakMissingTail(from: result)
            }
            phase = paused ? .paused : .listening
        }
    }

    /// Drive turn-taking from tests without a live microphone.
    func ingest(_ event: RecognitionEvent) async {
        await handleRecognition(event)
    }

    func tickSilence(now: ContinuousClock.Instant = .now) async {
        if let utterance = turnTaking.tick(now: now) {
            await handleRecognizedUtterance(utterance)
        }
    }

    private func subscribeToChunks() {
        chunkTask?.cancel()
        let stream = tutor.speakableChunks()
        chunkTask = Task { [weak self] in
            for await chunk in stream {
                guard let self, !Task.isCancelled else { return }
                await self.speak(chunk: chunk)
            }
        }
    }

    private func listenForRecognition() {
        recognitionTask?.cancel()
        guard let recognizer else { return }
        let stream = recognizer.events()
        recognitionTask = Task { [weak self] in
            for await event in stream {
                guard let self, !Task.isCancelled else { return }
                await self.handleRecognition(event)
            }
        }
    }

    private func handleRecognition(_ event: RecognitionEvent) async {
        guard !paused else { return }

        let preview = previewText(for: event)
        if !preview.isEmpty {
            lastHeard = preview
            if speechStartedAt == nil {
                speechStartedAt = .now
            }
            noteEngagement()
            maybeBargeIn(transcript: preview)
            if phase == .listening {
                phase = .learnerSpeaking
            }
        } else if case .restarted = event {
            // Keep the current speech window across a recognition restart.
        } else {
            speechStartedAt = nil
        }

        if let utterance = turnTaking.apply(event) {
            await handleRecognizedUtterance(utterance)
        }
    }

    private func previewText(for event: RecognitionEvent) -> String {
        switch event {
        case .partial(let text), .finalized(let text):
            return TurnTaking.join(turnTaking.committed, text)
        case .restarted, .failed:
            return turnTaking.currentText
        }
    }

    private func maybeBargeIn(transcript: String) {
        let duration = speechStartedAt.map { $0.duration(to: .now) } ?? .zero
        let action = BargeIn.action(
            phase: player.isSpeaking ? .speaking : (tutor.isGenerating ? .generating : phase),
            heardSpeech: !transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            transcript: transcript,
            spokenText: player.spokenText,
            speechDuration: duration
        )
        if action == .stopSpeakingAndCancelGeneration {
            bargeIn()
        }
    }

    private func bargeIn() {
        player.stopSpeaking()
        tutor.stopGeneration()
        speakTask?.cancel()
        speakTask = nil
        speechStartedAt = nil
        phase = .learnerSpeaking
    }

    /// Speak ordered review or tutor segments with the matching voice.
    /// Review quizzes use this path: zh prefix, en-US gloss, then zh ask.
    func speakOrderedSegments(_ segments: [SpokenSegment]) async {
        let usable = segments.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !usable.isEmpty else { return }
        phase = .speaking
        await player.speak(
            usable,
            chineseVoice: chineseVoice,
            rate: SpokenReplyPlanner.rate(for: tutor.level)
        )
        if !player.isSpeaking, !tutor.isGenerating {
            phase = paused ? .paused : .listening
        }
    }

    private func speak(chunk: SpeakableChunk) async {
        guard !paused else { return }
        guard spokenChunkIndexes.insert(chunk.index).inserted else { return }
        let segments = SpokenReplyPlanner.segments(for: chunk, level: tutor.level)
        guard !segments.isEmpty else { return }
        phase = .speaking
        await player.speak(
            segments,
            chineseVoice: chineseVoice,
            rate: SpokenReplyPlanner.rate(for: tutor.level)
        )
        if !player.isSpeaking, !tutor.isGenerating {
            phase = paused ? .paused : .listening
        }
    }

    private func speakMissingTail(from result: TutorTurnResult) async {
        guard !result.cancelled else { return }
        let chunks = SpeakableChunker.chunks(hanzi: result.spokenHanzi, english: result.spokenEnglish)
        for chunk in chunks where !spokenChunkIndexes.contains(chunk.index) {
            await speak(chunk: chunk)
        }
        if chunks.isEmpty, spokenChunkIndexes.isEmpty {
            let segments = SpokenReplyPlanner.segments(from: result, level: tutor.level)
            guard !segments.isEmpty else { return }
            phase = .speaking
            await player.speak(
                segments,
                chineseVoice: chineseVoice,
                rate: SpokenReplyPlanner.rate(for: tutor.level)
            )
        }
    }

    private func speakGreeting() async {
        let segments = SpokenReplyPlanner.segments(
            hanzi: tutor.hanzi,
            english: tutor.english,
            level: tutor.level
        )
        phase = .speaking
        await player.speak(
            segments,
            chineseVoice: chineseVoice,
            rate: SpokenReplyPlanner.rate(for: tutor.level)
        )
        phase = paused ? .paused : .listening
    }

    private func startSilenceTicker() {
        silenceTask?.cancel()
        silenceTask = Task { [weak self] in
            while let self, !Task.isCancelled {
                let interval: Duration = self.audioIdle ? .milliseconds(400) : .milliseconds(120)
                try? await Task.sleep(for: interval)
                guard !Task.isCancelled else { return }
                await self.tickSilence()
                self.refreshIdleAudio()
            }
        }
    }

    private func observeInterruptions() {
        if interruptionObserver != nil { return }
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            let typeValue = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            Task { @MainActor in
                self?.handleInterruption(typeValue: typeValue)
            }
        }
    }

    private func handleInterruption(typeValue: UInt?) {
        guard let typeValue, let type = AVAudioSession.InterruptionType(rawValue: typeValue) else {
            return
        }
        switch type {
        case .began:
            pause()
        case .ended:
            Task { await resume() }
        @unknown default:
            break
        }
    }

    func speakForService(_ segments: [SpokenSegment], voice: ChineseVoice) async {
        chineseVoice = voice
        await speakSegmentsForService(segments)
    }

    func speakSegmentsForService(_ segments: [SpokenSegment]) async {
        phase = .speaking
        await player.speak(
            segments,
            chineseVoice: chineseVoice,
            rate: SpokenReplyPlanner.rate(for: tutor.level)
        )
        phase = paused ? .paused : .listening
    }

    func stopSpeakingForService() {
        bargeIn()
    }

    func bargeInFromService() {
        bargeIn()
    }

    private func noteEngagement() {
        lastEngagedAt = .now
        setAudioIdle(false)
        onRuntimeActivity?()
    }

    private func refreshIdleAudio() {
        guard usesLiveAudio, !paused else { return }
        let idleFor = lastEngagedAt.duration(to: .now)
        let shouldIdle = idleFor > .seconds(20)
            && phase == .listening
            && !player.isSpeaking
            && !tutor.isGenerating
        setAudioIdle(shouldIdle)
    }

    private func setAudioIdle(_ idle: Bool) {
        guard audioIdle != idle else { return }
        audioIdle = idle
        audio.setIdle(idle)
    }
}
