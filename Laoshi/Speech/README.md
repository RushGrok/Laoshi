# Speech

On-device voice lives here.

- `OnDeviceSpeechService` uses Apple's Speech framework for Mandarin (`zh-CN`) and English (`en-US`) with `requiresOnDeviceRecognition`. Audio is not sent to a server.
- The microphone tap runs off the main actor. Buffers are appended through `SpeechAudioBufferSink` because Speech request types are not `Sendable`.
- Push-to-talk starts the mic; the recognized text is shown before it is sent to Teacher Colton.
- `AVSpeechSynthesizer` speaks Chinese with a Mandarin voice and English glosses with an English voice.
- `SpeechTextSplitter` decides which voice to use for each part of a reply.
- Speech rate is stored in settings so learners can slow Teacher Colton down.
