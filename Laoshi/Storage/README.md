# Storage

On-device memory for Laoshi. SwiftData holds known words, mistakes, conversation history, streak, and tone-stat hooks. Everything stays on the phone.

## Models

- `KnownWord`: unique hanzi plus SM-2 fields `ease`, `intervalDays`, `dueDate`, `lapses`, `repetitions`.
- `Mistake`: learner text, correction, linked hanzi, pattern, `repeatCount`, `resolved`.
- `ConversationSession` / `ConversationTurn`: persisted hanzi, English, and learner text.
- `LearnerRecord`: streak.
- `ToneErrorStat`: per-tone and tone-pair counters for sprint 8.

Schema changes go through `LaoshiSchemaV1` → `LaoshiSchemaV2` and `LaoshiMigrationPlan`.

## Public API

`MemoryStore` is the TutorEngine-facing entry point. See the type docs for a usage example.

- `teachingPlan(model:now:)` → due words, unresolved mistakes, compact `practiceHint`
- `recordTurn(_:)` → mistakes, SRS, resolution, streak. Conversation passes advance SM-2 only when the word is due; a fail lapses at most once per day. Spoken review still grades every answer.
- `isReviewRequest(_:)`, `startReview()`, `submitReviewAnswer(_:)`, `stopReview()`. `ReviewUtterance.hanzi` is Chinese only; Voice should speak `spokenSegments` in order, using `en-US` for English segments.
- `progress()` → words known, due today, streak, top mistakes
- `appendTurn(...)`, `recentSessions(limit:)`
- `recordToneAttempt` / `recordTonePairAttempt` for sprint 8

`SRSScheduler`, `ReviewScorer`, and `TeachingPlanProvider` are pure or query-only helpers with unit tests.

History and progress screens are secondary. Review happens by voice in conversation.
