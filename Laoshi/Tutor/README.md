# Tutor

Sprint 5 adds the tutor brain as standalone pieces: `PromptBuilder`, the tagged reply parser, `TutorReplyPostProcessor` (on-device script and pinyin), `LevelAdjuster`, and later-sprint stubs. `TutorEngine` still owns the caption and, after sprint 4, the streaming transcript. Wiring the brain into `TutorEngine` waits until the sprint 4 chat PR lands.
