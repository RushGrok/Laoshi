import Foundation
import Observation
import os
import SwiftData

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
    private(set) var liveCorrection = ""
    private(set) var liveNote = ""
    private(set) var isGenerating = false
    private(set) var metrics = GenerationMetricsSnapshot.empty
    /// Bumps when the transcript should auto-scroll. Throttled with token flushes.
    private(set) var scrollTick = 0
    /// Last prompt sent to `LLMService.generate`. Empty until the first turn.
    private(set) var lastPrompt = ""
    /// Last completed or cancelled tutor turn, ready for speech or display.
    private(set) var lastTurnResult: TutorTurnResult?
    /// Last spoken-review step. Voice speaks `spokenSegments` in array order.
    private(set) var lastReviewUtterance: ReviewUtterance?

    private let llm: any LLMService
    /// Reloads the model after a memory warning, background, or idle unload.
    var ensureModelLoaded: (@MainActor () async -> Void)?
    /// Restarts the runtime idle timer when a turn starts or finishes.
    var onRuntimeActivity: (@MainActor () -> Void)?
    /// Thermal or Low Power Mode asks the prompt for a shorter finished reply.
    var prefersShortReplies: (@MainActor () -> Bool)?
    private let attention: any AttentionService
    private let uiFlushInterval: Duration
    private let levelAdjuster: LevelAdjuster
    private let defaults: UserDefaults
    private var modelContext: ModelContext?
    /// Memory API for SRS, teaching plans, spoken review, and history.
    private var memory: MemoryStore?
    private var generationTask: Task<Void, Never>?
    private var flushTask: Task<Void, Never>?
    private var batcher = TokenBatcher()
    private var meter = GenerationMeter()
    private var generationStartedAt: ContinuousClock.Instant?
    private let logger = Logger(subsystem: "com.example.laoshi", category: "llm")
    /// Raw streamed model text, which may be tagged HANZI / ENGLISH lines.
    private var liveRaw = ""
    private var pendingLearnerText = ""
    private var recentAccuracy: [Bool] = []
    private var turnsSinceLevelChange = 0
    private var turnResultContinuations: [UUID: AsyncStream<TutorTurnResult>.Continuation] = [:]
    private var chunkContinuations: [UUID: AsyncStream<SpeakableChunk>.Continuation] = [:]
    private var emittedChunkCount = 0

    /// Selected on-device model. PromptBuilder uses this for the token budget.
    var model: ModelChoice
    var script: ChineseScript

    init(
        llm: any LLMService,
        attention: any AttentionService = MockAttentionService(),
        level: LearnerLevel = .default,
        uiFlushInterval: Duration = .milliseconds(50),
        model: ModelChoice = .default,
        script: ChineseScript = .default,
        modelContext: ModelContext? = nil,
        levelAdjuster: LevelAdjuster = LevelAdjuster(),
        defaults: UserDefaults = .standard,
        restorePersistedLevel: Bool = true
    ) {
        self.llm = llm
        self.attention = attention
        self.uiFlushInterval = uiFlushInterval
        self.model = model
        self.script = script
        self.modelContext = modelContext
        if let modelContext {
            self.memory = MemoryStore(context: modelContext)
        }
        self.levelAdjuster = levelAdjuster
        self.defaults = defaults
        if restorePersistedLevel, let stored = defaults.string(forKey: Self.levelDefaultsKey),
           let restored = LearnerLevel(rawValue: stored)
        {
            self.level = restored
        } else {
            self.level = level
        }
        greet()
    }

    func attach(modelContext: ModelContext) {
        self.modelContext = modelContext
        self.memory = MemoryStore(context: modelContext)
    }

    /// Storage attaches here so conversation turns and spoken review can persist.
    func attach(memory: MemoryStore) {
        self.memory = memory
        self.modelContext = memory.context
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
        Task { await handleLearnerUtterance(utterance) }
    }

    /// Shared entry point for the chat UI and the later speech path.
    /// Runs attention gating, prompt building, generation, parse/post-process,
    /// correction logging, and level adjustment.
    @discardableResult
    func handleLearnerUtterance(_ text: String) async -> LearnerTurnOutcome {
        guard AttentionGate.shouldRespond(utterance: text, using: attention) else { return .ignored }
        guard beginTurn(text) else { return .skipped }
        if isGenerating {
            await generationTask?.value
        }
        if let lastTurnResult {
            return lastTurnResult.cancelled ? .cancelled(lastTurnResult) : .completed(lastTurnResult)
        }
        return .cancelled(nil)
    }

    /// Sends a typed learner turn and streams Laoshi's reply.
    /// Kept for the sprint 4 chat UI and existing tests. Prefer `handleLearnerUtterance`.
    func send(_ utterance: String) {
        _ = beginTurn(utterance)
    }

    /// Cancels the in-flight generation Task. Safe to call when idle or more than once.
    /// Partial Laoshi text stays in the transcript. Sprint 7 barge-in can call this.
    func stopGeneration() {
        generationTask?.cancel()
        flushTask?.cancel()
        llm.cancel()
    }

    /// SpeechService can subscribe without parsing model tags.
    func turnResults() -> AsyncStream<TutorTurnResult> {
        AsyncStream { continuation in
            let id = UUID()
            turnResultContinuations[id] = continuation
            continuation.onTermination = { [weak self] _ in
                Task { @MainActor in
                    self?.turnResultContinuations[id] = nil
                }
            }
        }
    }

    /// Sentence-sized speakable chunks, emitted as tagged lines complete.
    func speakableChunks() -> AsyncStream<SpeakableChunk> {
        AsyncStream { continuation in
            let id = UUID()
            chunkContinuations[id] = continuation
            continuation.onTermination = { [weak self] _ in
                Task { @MainActor in
                    self?.chunkContinuations[id] = nil
                }
            }
        }
    }

    @discardableResult
    private func beginTurn(_ utterance: String) -> Bool {
        let trimmed = utterance.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        guard !isGenerating else { return false }

        messages.append(ChatMessage(speaker: .learner, hanzi: trimmed))
        pendingLearnerText = trimmed
        lastTurnResult = nil
        lastReviewUtterance = nil

        if handleReviewIfNeeded(trimmed) {
            pendingLearnerText = ""
            return true
        }

        try? memory?.appendTurn(speaker: .learner, hanzi: trimmed, learnerText: trimmed)
        startGeneration(prompt: buildPrompt(for: trimmed))
        emittedChunkCount = 0
        return true
    }

    private func buildPrompt(for utterance: String) -> String {
        let history = messages.dropLast().map { message in
            PromptTurn(
                speaker: message.speaker == .learner ? .learner : .laoshi,
                hanzi: message.hanzi,
                pinyin: message.pinyin,
                english: message.english
            )
        }
        let plan = (try? memory?.teachingPlan(model: model)) ?? .empty
        let built = PromptBuilder.build(
            PromptContext(
                level: level,
                model: model,
                knownWords: plan.promptKnownWords.isEmpty ? loadKnownWords() : plan.promptKnownWords,
                mistakes: plan.promptMistakes.isEmpty ? loadMistakes() : plan.promptMistakes,
                history: Array(history),
                learnerUtterance: utterance,
                practiceHint: plan.practiceHint,
                shortReply: prefersShortReplies?() ?? false
            )
        )
        lastPrompt = built.rendered
        return built.rendered
    }

    private func startGeneration(prompt: String) {
        generationTask?.cancel()
        flushTask?.cancel()
        flushTask = nil
        batcher = TokenBatcher()
        liveRaw = ""
        clearLiveTurn()
        meter = GenerationMeter()
        meter.start()
        metrics = .empty
        isGenerating = true
        generationStartedAt = ContinuousClock.now
        bumpScroll()

        onRuntimeActivity?()
        generationTask = Task { [weak self] in
            guard let self else { return }
            await self.consumeStream(prompt: prompt)
        }
    }

    nonisolated private func consumeStream(prompt: String) async {
        let llm = await MainActor.run { () -> any LLMService in
            self.onRuntimeActivity?()
            return self.llm
        }
        await ensureModelLoaded?()
        do {
            // Drain tokens off the UI actor. Each record hop is a cheap MainActor call.
            for try await token in llm.generate(prompt: prompt) {
                try Task.checkCancellation()
                await MainActor.run {
                    self.record(token: token)
                }
            }
            try Task.checkCancellation()
            await MainActor.run {
                self.finishGeneration(cancelled: false)
            }
        } catch is CancellationError {
            await MainActor.run {
                self.finishGeneration(cancelled: true)
            }
        } catch {
            await MainActor.run {
                self.finishGeneration(cancelled: true)
            }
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
        liveRaw += chunk
        liveHanzi = Self.streamingHanzi(from: liveRaw)
        hanzi = liveHanzi
        emitReadyChunks(force: false)
        metrics = GenerationMetricsSnapshot(meter: meter)
        bumpScroll()
    }

    private func finishGeneration(cancelled: Bool) {
        flushTask?.cancel()
        flushTask = nil
        flushPendingTokens()

        if !liveRaw.isEmpty {
            let finished = Self.finishedReply(from: liveRaw, level: level, script: script)
            liveHanzi = finished.hanzi
            if cancelled {
                livePinyin = finished.pinyin
                liveEnglish = finished.english
            } else {
                livePinyin = finished.pinyin
                liveEnglish = finished.english
                liveCorrection = finished.correction
                liveNote = finished.note
            }
            let reply = ChatMessage(
                speaker: .laoshi,
                hanzi: liveHanzi,
                pinyin: livePinyin,
                english: liveEnglish,
                correction: cancelled ? "" : liveCorrection,
                note: cancelled ? "" : liveNote
            )
            messages.append(reply)
            hanzi = reply.hanzi
            pinyin = reply.pinyin
            english = reply.english
            persistLaoshiTurn(reply)

            if !cancelled {
                scoreCompletedTurn(reply: finished)
            }

            emitReadyChunks(force: true, hanzi: reply.hanzi, english: reply.english)

            publishTurnResult(
                TutorTurnResult(
                    learnerText: pendingLearnerText,
                    spokenHanzi: reply.hanzi,
                    spokenEnglish: reply.english,
                    pinyin: reply.pinyin,
                    fix: reply.correction,
                    note: reply.note,
                    cancelled: cancelled,
                    message: reply
                )
            )
        }

        pendingLearnerText = ""

        metrics = finishedMetrics()
        logGenerationMetrics()
        pendingLearnerText = ""
        clearLiveTurn()
        isGenerating = false
        generationTask = nil
        generationStartedAt = nil
        bumpScroll()
        onRuntimeActivity?()
    }

    private func scoreCompletedTurn(reply: TutorReply) {
        let learnerText = pendingLearnerText
        guard !learnerText.isEmpty else { return }

        let words = Self.wordAttempts(from: learnerText, reply: reply)
        let score = CorrectionLogger.score(learnerText: learnerText, reply: reply, words: words)
        if let memory {
            do {
                try memory.recordTurn(score)
            } catch {
                if let modelContext {
                    try? CorrectionLogger.record(score, in: modelContext)
                }
            }
        } else if let modelContext {
            try? CorrectionLogger.record(score, in: modelContext)
        }

        recentAccuracy.append(score.wasCorrect)
        turnsSinceLevelChange += 1
        let progress = try? memory?.progress()
        let next = levelAdjuster.adjustedLevel(
            current: level,
            recent: recentAccuracy,
            turnsSinceChange: turnsSinceLevelChange,
            progress: progress
        )
        if next != level {
            level = next
            turnsSinceLevelChange = 0
        }
        defaults.set(level.rawValue, forKey: Self.levelDefaultsKey)
    }

    private func loadKnownWords() -> [PromptKnownWord] {
        guard let modelContext else { return [] }
        var descriptor = FetchDescriptor<KnownWord>(
            sortBy: [SortDescriptor(\.lastSeen, order: .reverse)]
        )
        descriptor.fetchLimit = 8
        let rows = (try? modelContext.fetch(descriptor)) ?? []
        return rows.map {
            PromptKnownWord(hanzi: $0.hanzi, pinyin: $0.pinyin, english: $0.english)
        }
    }

    private func loadMistakes() -> [PromptMistake] {
        guard let modelContext else { return [] }
        var descriptor = FetchDescriptor<Mistake>(
            predicate: #Predicate { $0.resolved == false },
            sortBy: [SortDescriptor(\.date, order: .reverse)]
        )
        descriptor.fetchLimit = 3
        let rows = (try? modelContext.fetch(descriptor)) ?? []
        return rows.map { PromptMistake(text: $0.text, correction: $0.correction) }
    }

    private func clearLiveTurn() {
        liveHanzi = ""
        livePinyin = ""
        liveEnglish = ""
        liveCorrection = ""
        liveNote = ""
        liveRaw = ""
    }

    /// During streaming, hide tutor-brain tags so the live bubble stays readable.
    static func streamingHanzi(from raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard looksLikeTaggedReply(trimmed) else { return raw }
        guard trimmed.uppercased().contains("HANZI:") || trimmed.contains("汉字:") else {
            return ""
        }
        let parsed = TutorReplyParser.parse(trimmed)
        if parsed.usedFallback {
            return parsed.hanzi.contains("HANZI") ? "" : parsed.hanzi
        }
        return parsed.hanzi
    }

    /// Map a finished model reply onto the chat bubble fields.
    static func caption(from raw: String, level: LearnerLevel) -> TutorCaption {
        let finished = finishedReply(from: raw, level: level, script: .default)
        return TutorCaption(
            hanzi: finished.hanzi,
            pinyin: finished.pinyin,
            english: finished.english
        )
    }

    static func finishedReply(
        from raw: String,
        level: LearnerLevel,
        script: ChineseScript
    ) -> TutorReply {
        var parsed = TutorReplyParser.parse(raw)
        if parsed.hanzi.isEmpty {
            parsed.hanzi = streamingHanzi(from: raw)
        }
        var final = TutorReplyPostProcessor.finalize(parsed, script: script)
        if final.english.isEmpty, level == .beginner {
            final.english = BeginnerCaption.annotate(final.hanzi).english
        }
        if final.pinyin.isEmpty, !final.hanzi.isEmpty {
            final.pinyin = PinyinGenerator.pinyin(for: final.hanzi)
        }
        return final
    }

    static func wordAttempts(from learnerText: String, reply: TutorReply) -> [WordAttempt] {
        let hanzi = learnerText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard hanzi.unicodeScalars.contains(where: { (0x4E00...0x9FFF).contains($0.value) }) else {
            return []
        }
        return [
            WordAttempt(
                hanzi: hanzi,
                pinyin: PinyinGenerator.pinyin(for: hanzi),
                english: "",
                correct: CorrectionLogger.score(learnerText: learnerText, reply: reply).wasCorrect
            )
        ]
    }

    private static func looksLikeTaggedReply(_ raw: String) -> Bool {
        let tags = ["HANZI:", "ENGLISH:", "FIX:", "NOTE:", "PINYIN:", "汉字:", "拼音:"]
        let upper = raw.uppercased()
        return tags.contains { tag in
            upper.contains(tag) || tag.hasPrefix(upper)
        }
    }

    private func publishTurnResult(_ result: TutorTurnResult) {
        lastTurnResult = result
        for continuation in turnResultContinuations.values {
            continuation.yield(result)
        }
    }

    private func emitReadyChunks(force: Bool, hanzi: String? = nil, english: String? = nil) {
        let parsed = TutorReplyParser.parse(liveRaw)
        let hanziText = hanzi ?? parsed.hanzi
        let englishText = english ?? parsed.english
        guard !hanziText.isEmpty else { return }

        let hanziReady = force || taggedLineIsComplete("HANZI", in: liveRaw)
        guard hanziReady else { return }

        if level == .beginner {
            guard !englishText.isEmpty else { return }
            if !force {
                guard taggedLineIsComplete("ENGLISH", in: liveRaw) else { return }
            }
        }

        let spokenHanzi = TruncatedReply.spoken(hanziText, truncated: force && TruncatedReply.looksTruncated(liveRaw))
        let spokenEnglish = TruncatedReply.spoken(englishText, truncated: force && TruncatedReply.looksTruncated(liveRaw))
        let chunks = SpeakableChunker.chunks(hanzi: spokenHanzi, english: spokenEnglish)
        guard emittedChunkCount < chunks.count else { return }
        for chunk in chunks[emittedChunkCount...] {
            for continuation in chunkContinuations.values {
                continuation.yield(chunk)
            }
        }
        emittedChunkCount = chunks.count
    }

    private func taggedLineIsComplete(_ tag: String, in raw: String) -> Bool {
        let marker = "\(tag):"
        guard let range = raw.range(of: marker, options: [.caseInsensitive]) else { return false }
        let after = raw[range.upperBound...]
        return after.contains("\n")
    }

    /// Spoken review stays off the LLM path. Voice can call `MemoryStore` directly.
    private func handleReviewIfNeeded(_ utterance: String) -> Bool {
        guard let memory else { return false }
        do {
            if memory.isReviewActive {
                try memory.appendTurn(speaker: .learner, hanzi: utterance, learnerText: utterance)
                if memory.isReviewStop(utterance) {
                    showReview(try memory.stopReview())
                } else {
                    showReview(try memory.submitReviewAnswer(utterance))
                }
                return true
            }
            if memory.isReviewRequest(utterance) {
                try memory.appendTurn(speaker: .learner, hanzi: utterance, learnerText: utterance)
                showReview(try memory.startReview())
                return true
            }
        } catch {
            return false
        }
        return false
    }

    private func showReview(_ step: ReviewUtterance) {
        lastReviewUtterance = step
        let reply = ChatMessage(
            speaker: .laoshi,
            hanzi: step.hanzi,
            pinyin: step.pinyin,
            english: step.english
        )
        messages.append(reply)
        hanzi = reply.hanzi
        pinyin = reply.pinyin
        english = reply.english
        publishTurnResult(
            TutorTurnResult(
                learnerText: pendingLearnerText,
                spokenHanzi: reply.hanzi,
                spokenEnglish: reply.english,
                pinyin: reply.pinyin,
                fix: "",
                note: "",
                cancelled: false,
                message: reply
            )
        )
        bumpScroll()
    }

    private func persistLaoshiTurn(_ reply: ChatMessage) {
        try? memory?.appendTurn(
            speaker: .laoshi,
            hanzi: reply.hanzi,
            pinyin: reply.pinyin,
            english: reply.english
        )
    }

    private func bumpScroll() {
        scrollTick += 1
    }

    private func elapsedSinceStart() -> Duration {
        guard let generationStartedAt else { return .zero }
        return generationStartedAt.duration(to: ContinuousClock.now)
    }

    private func finishedMetrics() -> GenerationMetricsSnapshot {
        var snapshot = GenerationMetricsSnapshot(meter: meter, peakMemoryBytes: currentPeakMemoryBytes())
        if let mlx = llm as? MLXLLMService {
            let report = mlx.lastReport
            snapshot.tokensPerSecond = report.tokensPerSecond
            snapshot.tokenCount = report.tokenCount
            if snapshot.timeToFirstToken == nil {
                snapshot.timeToFirstToken = report.timeToFirstToken
            }
        }
        return snapshot
    }

    private func currentPeakMemoryBytes() -> UInt64 {
        if let mlx = llm as? MLXLLMService {
            return max(mlx.peakMemoryBytes, ProcessMemory.footprintBytes())
        }
        return ProcessMemory.footprintBytes()
    }

    private func logGenerationMetrics() {
        let ttft = metrics.timeToFirstToken?.milliseconds ?? 0
        logger.info(
            "Tutor metrics ttftMs=\(ttft, privacy: .public) tokPerSec=\(self.metrics.tokensPerSecond, privacy: .public) tokens=\(self.metrics.tokenCount, privacy: .public) peakMemoryBytes=\(self.metrics.peakMemoryBytes ?? 0, privacy: .public)"
        )
    }

    private static let levelDefaultsKey = "learnerLevel"
}
