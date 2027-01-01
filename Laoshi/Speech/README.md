# Speech

Sprint 7 is voice-first. While Laoshi is in the foreground it listens on one shared `AVAudioEngine` tap, recognizes Mandarin on device, and speaks replies with `AVSpeechSynthesizer`.

- iOS 26+: `SpeechAnalyzer` / `SpeechTranscriber` for `zh-CN` or `zh-TW`
- iOS 18–25: `SFSpeechRecognizer` with `requiresOnDeviceRecognition`
- `TurnTaking` ends an utterance from silence plus recognizer finals
- `VoiceConversationSession` calls `TutorEngine.handleLearnerUtterance` and speaks `speakableChunks()` sentence by sentence. Review turns speak `ReviewUtterance.spokenSegments` in order. The voice type is named apart from the persisted `ConversationSession` history model.
- Barge-in stops speech and calls the idempotent `stopGeneration()`
- `SharedAudioEngine.buffers()` is the pitch-tracking hook for sprint 8
- `SpeechService` and `MockSpeechService` stay in place for tests and the simulator
