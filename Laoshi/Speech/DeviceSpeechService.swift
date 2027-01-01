import Foundation

/// Live `SpeechService` backed by the shared conversation session.
/// The original protocol stays in place so `MockSpeechService` still works.
final class DeviceSpeechService: SpeechService, @unchecked Sendable {
    private let session: VoiceConversationSession

    @MainActor
    init(session: VoiceConversationSession) {
        self.session = session
    }

    func speak(_ text: String, voice: ChineseVoice) {
        Task { @MainActor in
            let segments = [SpokenSegment(language: .chinese, text: text)]
            await self.session.speakForService(segments, voice: voice)
        }
    }

    func stopSpeaking() {
        Task { @MainActor in
            self.session.stopSpeakingForService()
        }
    }

    func startListening() -> AsyncStream<String> {
        AsyncStream { continuation in
            continuation.finish()
        }
    }

    func stopListening() {
        Task { @MainActor in
            self.session.pause()
        }
    }
}
