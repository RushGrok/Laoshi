# Tutor

`TutorEngine` owns the transcript, streams Laoshi replies from `LLMService`, and cancels generation with Swift Task cancellation. After a stream finishes, tagged or plain replies are parsed and mapped onto `ChatMessage.hanzi` / `pinyin` / `english`.

Sprint 5 adds the tutor brain as standalone pieces: `PromptBuilder`, the tagged reply parser, `TutorReplyPostProcessor` (on-device script and pinyin), `LevelAdjuster`, and later-sprint stubs. Full prompt-builder wiring can follow now that streaming chat is in the tree.
