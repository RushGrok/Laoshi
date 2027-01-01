# Speech

Sprint 7 is voice-first. While Laoshi is in the foreground it listens on one shared `AVAudioEngine` tap, recognizes Mandarin on device, and speaks replies with `AVSpeechSynthesizer`.

- iOS 26+: `SpeechAnalyzer` / `SpeechTranscriber` for `zh-CN` or `zh-TW`. Mic frames are converted to `SpeechAnalyzer.bestAvailableAudioFormat` before `AnalyzerInput`.
- iOS 18–25: `SFSpeechRecognizer` with `requiresOnDeviceRecognition`. Mic frames are converted to 16 kHz mono Float32.
- `SharedAudioEngine` rebuilds the tap after route, format, idle buffer-size, or engine-configuration changes, including TTS start and headphone plug/unplug.
- `TurnTaking` ends an utterance from silence plus recognizer finals
- `VoiceConversationSession` calls `TutorEngine.handleLearnerUtterance` and speaks `speakableChunks()` sentence by sentence. Review turns speak `ReviewUtterance.spokenSegments` in order. The voice type is named apart from the persisted `ConversationSession` history model.
- Barge-in stops speech and calls the idempotent `stopGeneration()`
- `SharedAudioEngine.buffers()` is the pitch-tracking hook for sprint 8
- `SpeechService` and `MockSpeechService` stay in place for tests and the simulator
