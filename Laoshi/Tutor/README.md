# Tutor

`TutorEngine` builds a Qwen prompt, streams Laoshi replies from `LLMService`, and cancels generation with Swift Task cancellation. After a stream finishes, the reply is parsed, pinyin and script are filled on device, and mistakes plus known words are logged. Speech calls `handleLearnerUtterance`, listens to `speakableChunks()`, and reads the final `TutorTurnResult` without parsing tags.

Sprint 9 memory lives in `MemoryStore`. Pass `TeachingPlan.practiceHint` into `PromptContext.practiceHint`, and call the spoken-review methods when the learner says "let's review" or "复习". `LevelAdjuster` can take a `LearnerProgressSnapshot` so recurring mistakes hold a promotion.

## How Voice should speak a review turn

`ReviewUtterance.hanzi` is pure Chinese. Do not send the English gloss through the zh-CN voice. `VoiceConversationSession` speaks `lastReviewUtterance.spokenSegments` through `speakOrderedSegments`.

Speak `spokenSegments` in array order:

1. Quiz prompt: `zh-CN` prefix such as `我们复习。`, then `en-US` `englishGloss` such as `hungry`, then `zh-CN` `用中文怎么说？`.
2. Retry: one `zh-CN` segment, `再试一次。`
3. Idle, empty, or finished lines: `zh-CN` hanzi, then the `en-US` caption in `english`.

`english` stays the on-screen English caption. `englishGloss` is only the word being quizzed.
