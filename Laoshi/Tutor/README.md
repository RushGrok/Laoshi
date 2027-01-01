# Tutor

`TutorEngine` builds a Qwen prompt, streams Laoshi replies from `LLMService`, and cancels generation with Swift Task cancellation. After a stream finishes, the reply is parsed, pinyin and script are filled on device, and mistakes plus known words are logged. Speech calls `handleLearnerUtterance`, listens to `speakableChunks()`, and reads the final `TutorTurnResult` without parsing tags.

Sprint 9 memory lives in `MemoryStore`. Pass `TeachingPlan.practiceHint` into `PromptContext.practiceHint`, and call the spoken-review methods when the learner says "let's review" or "复习". `LevelAdjuster` can take a `LearnerProgressSnapshot` so recurring mistakes hold a promotion.
