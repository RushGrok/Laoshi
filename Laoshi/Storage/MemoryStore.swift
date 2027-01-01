import Foundation
import SwiftData

/// TutorEngine-facing memory API. Voice and the tutor brain should call this
/// instead of fetching SwiftData rows themselves.
///
/// Typical conversation turn:
/// ```
/// if memory.isReviewRequest(utterance) {
///     let prompt = try memory.startReview()
///     speak(prompt)
///     return
/// }
/// if memory.isReviewActive {
///     let step = try memory.submitReviewAnswer(utterance)
///     speak(step)
///     return
/// }
///
/// Speak `ReviewUtterance.spokenSegments` in order: zh-CN for `.chinese`,
/// en-US for `.english`. `hanzi` itself stays pure Chinese.
/// let plan = try memory.teachingPlan(model: model)
/// let prompt = PromptBuilder.build(
///     PromptContext(
///         level: level,
///         model: model,
///         knownWords: plan.promptKnownWords,
///         mistakes: plan.promptMistakes,
///         history: history,
///         learnerUtterance: utterance,
///         practiceHint: plan.practiceHint
///     )
/// )
/// try memory.recordTurn(score)
/// try memory.appendTurn(speaker: .learner, hanzi: utterance, learnerText: utterance)
/// ```
@MainActor
final class MemoryStore {
    let context: ModelContext
    let review: SpokenReviewSession
    private var currentSession: ConversationSession?

    init(context: ModelContext, review: SpokenReviewSession = SpokenReviewSession()) {
        self.context = context
        self.review = review
    }

    var isReviewActive: Bool { review.isActive }

    func isReviewRequest(_ utterance: String) -> Bool {
        ReviewCue.isStart(utterance)
    }

    func isReviewStop(_ utterance: String) -> Bool {
        ReviewCue.isStop(utterance)
    }

    /// Records mistakes, known words, SRS, mistake resolution, and the streak.
    func recordTurn(_ score: LearnerTurnScore, now: Date = .now) throws {
        try CorrectionLogger.record(score, in: context)
        try LearnerProgress.markPractice(in: context, now: now)
        try context.save()
    }

    func teachingPlan(model: ModelChoice = .default, now: Date = .now) throws -> TeachingPlan {
        try TeachingPlanProvider.plan(in: context, model: model, now: now)
    }

    func progress(now: Date = .now) throws -> LearnerProgressSnapshot {
        try LearnerProgress.snapshot(in: context, now: now)
    }

    func startReview(now: Date = .now) throws -> ReviewUtterance {
        try ensureSession()
        let prompt = try review.start(in: context, now: now)
        try appendTurn(
            speaker: .laoshi,
            hanzi: prompt.hanzi,
            pinyin: prompt.pinyin,
            english: prompt.english
        )
        return prompt
    }

    /// Scores `recognized`, updates SRS, and persists the Laoshi feedback turn.
    /// Persist the learner utterance with `appendTurn` first if history should keep it.
    func submitReviewAnswer(_ recognized: String, now: Date = .now) throws -> ReviewUtterance {
        let step = try review.submit(recognized: recognized, in: context, now: now)
        try LearnerProgress.markPractice(in: context, now: now)
        try appendTurn(
            speaker: .laoshi,
            hanzi: step.hanzi,
            pinyin: step.pinyin,
            english: step.english
        )
        try context.save()
        return step
    }

    func stopReview() throws -> ReviewUtterance {
        let step = review.stop()
        try appendTurn(
            speaker: .laoshi,
            hanzi: step.hanzi,
            pinyin: step.pinyin,
            english: step.english
        )
        return step
    }

    @discardableResult
    func ensureSession(now: Date = .now) throws -> ConversationSession {
        if let currentSession {
            return currentSession
        }
        let session = ConversationSession(startedAt: now, title: "Practice")
        context.insert(session)
        currentSession = session
        try context.save()
        return session
    }

    func appendTurn(
        speaker: ChatSpeaker,
        hanzi: String,
        pinyin: String = "",
        english: String = "",
        learnerText: String = "",
        now: Date = .now
    ) throws {
        let session = try ensureSession(now: now)
        let turn = ConversationTurn(
            date: now,
            speaker: speaker,
            hanzi: hanzi,
            pinyin: pinyin,
            english: english,
            learnerText: learnerText.isEmpty && speaker == .learner ? hanzi : learnerText,
            session: session
        )
        context.insert(turn)
        session.turns.append(turn)
        try context.save()
    }

    func endSession(now: Date = .now) throws {
        currentSession?.endedAt = now
        currentSession = nil
        try context.save()
    }

    /// Newest sessions first. Keep `limit` small; history is a secondary view.
    func recentSessions(limit: Int = 30) throws -> [ConversationSession] {
        var descriptor = FetchDescriptor<ConversationSession>(
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
        )
        descriptor.fetchLimit = max(limit, 0)
        return try context.fetch(descriptor)
    }

    /// Sprint 8 hook: persist a single-tone attempt.
    func recordToneAttempt(tone: Int, correct: Bool) throws {
        try ToneStatsStore.recordToneAttempt(tone: tone, correct: correct, in: context)
        try context.save()
    }

    /// Sprint 8 hook: persist a tone-pair attempt.
    func recordTonePairAttempt(first: Int, second: Int, correct: Bool) throws {
        try ToneStatsStore.recordTonePairAttempt(first: first, second: second, correct: correct, in: context)
        try context.save()
    }

    func toneStats() throws -> [ToneErrorStatSnapshot] {
        try ToneStatsStore.snapshots(in: context)
    }
}
