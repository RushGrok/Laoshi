import Foundation
import Observation

enum LearnerLevel: String, CaseIterable, Sendable {
    case beginner
    case intermediate
    case advanced

    static let `default` = LearnerLevel.beginner
}

@MainActor
@Observable
final class TutorEngine {
    var hanzi = ""
    var pinyin = ""
    var english = ""
    var level: LearnerLevel

    /// Completed transcript turns. The in-flight Laoshi reply lives in the live* fields
    /// so token flushes do not rewrite this array.
    private(set) var messages: [ChatMessage] = []
    private(set) var liveHanzi = ""
    private(set) var livePinyin = ""
    private(set) var liveEnglish = ""
    private(set) var isGenerating = false
    private(set) var metrics = GenerationMetricsSnapshot.empty
    /// Bumps when the transcript should auto-scroll. Throttled with token flushes.
    private(set) var scrollTick = 0

    private let llm: any LLMService
    private let attention: any AttentionService
    private let uiFlushInterval: Duration
    private var generationTask: Task<Void, Never>?
    private var flushTask: Task<Void, Never>?
    private var batcher = TokenBatcher()
    private var meter = GenerationMeter()
    private var generationStartedAt: ContinuousClock.Instant?

    init(
        llm: any LLMService,
        attention: any AttentionService = MockAttentionService(),
        level: LearnerLevel = .default,
        uiFlushInterval: Duration = .milliseconds(50)
    ) {
        self.llm = llm
        self.attention = attention
        self.level = level
        self.uiFlushInterval = uiFlushInterval
        greet()
    }

    func greet() {
        _ = llm
        // Beginner default: short phrase, with pinyin and English always shown.
        hanzi = "你好！"
        pinyin = "Nǐ hǎo!"
        english = "Hi!"
        messages = [
            ChatMessage(speaker: .laoshi, hanzi: hanzi, pinyin: pinyin, english: english)
        ]
        clearLiveTurn()
        isGenerating = false
    }

    /// Responds to recognized speech only when the learner is addressing the tutor.
    func handleSpeech(_ utterance: String) {
        guard attention.isAddressingTutor else { return }
        send(utterance)
    }

    /// Sends a typed or spoken learner turn and streams Laoshi's reply.
    func send(_ utterance: String) {
        let trimmed = utterance.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard !isGenerating else { return }

        messages.append(ChatMessage(speaker: .learner, hanzi: trimmed))
        startGeneration(prompt: trimmed)
    }

    /// Cancels the in-flight generation Task. Partial Laoshi text stays in the transcript.
    func stopGeneration() {
        guard isGenerating else { return }
        generationTask?.cancel()
        llm.cancel()
    }

    private func startGeneration(prompt: String) {
        generationTask?.cancel()
        flushTask?.cancel()
        flushTask = nil
        batcher = TokenBatcher()
        clearLiveTurn()
        meter = GenerationMeter()
        meter.start()
        metrics = .empty
        isGenerating = true
        generationStartedAt = ContinuousClock.now
        bumpScroll()

        generationTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.consumeStream(prompt: prompt)
        }
    }

    private func consumeStream(prompt: String) async {
        do {
            for try await token in llm.generate(prompt: prompt) {
                try Task.checkCancellation()
                record(token: token)
            }
            try Task.checkCancellation()
            finishGeneration(cancelled: false)
        } catch is CancellationError {
            finishGeneration(cancelled: true)
        } catch {
            finishGeneration(cancelled: true)
        }
    }

    private func record(token: String) {
        let offset = elapsedSinceStart()
        meter.recordToken(at: offset)
        batcher.append(token)
        scheduleFlush()
    }

    private func scheduleFlush() {
        guard flushTask == nil else { return }
        let interval = uiFlushInterval
        flushTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: interval)
            guard let self, !Task.isCancelled else { return }
            self.flushTask = nil
            self.flushPendingTokens()
        }
    }

    private func flushPendingTokens() {
        let chunk = batcher.flush()
        guard !chunk.isEmpty else { return }
        liveHanzi += chunk
        hanzi = liveHanzi
        metrics = GenerationMetricsSnapshot(meter: meter)
        bumpScroll()
    }

    private func finishGeneration(cancelled: Bool) {
        flushTask?.cancel()
        flushTask = nil
        flushPendingTokens()

        if !liveHanzi.isEmpty {
            if !cancelled {
                let caption = BeginnerCaption.annotate(liveHanzi)
                livePinyin = caption.pinyin
                liveEnglish = caption.english
            }
            let reply = ChatMessage(
                speaker: .laoshi,
                hanzi: liveHanzi,
                pinyin: livePinyin,
                english: liveEnglish
            )
            messages.append(reply)
            hanzi = reply.hanzi
            pinyin = reply.pinyin
            english = reply.english
        }

        metrics = GenerationMetricsSnapshot(meter: meter)
        clearLiveTurn()
        isGenerating = false
        generationTask = nil
        generationStartedAt = nil
        bumpScroll()
    }

    private func clearLiveTurn() {
        liveHanzi = ""
        livePinyin = ""
        liveEnglish = ""
    }

    private func bumpScroll() {
        scrollTick += 1
    }

    private func elapsedSinceStart() -> Duration {
        guard let generationStartedAt else { return .zero }
        return generationStartedAt.duration(to: ContinuousClock.now)
    }
}
