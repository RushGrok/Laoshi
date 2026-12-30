import Foundation

enum ChineseVoice: String, CaseIterable, Sendable {
    case mainland = "zh-CN"
    case taiwan = "zh-TW"
}

/// Speech playback and a continuous listening session.
/// Later sprints start listening when the app is active and pause it in the background.
protocol SpeechService: AnyObject, Sendable {
    func speak(_ text: String, voice: ChineseVoice)
    func stopSpeaking()
    func startListening() -> AsyncStream<String>
    func stopListening()
}

/// No-op speech stand-in until AVSpeechSynthesizer and Speech are wired up.
final class MockSpeechService: SpeechService, Sendable {
    func speak(_ text: String, voice: ChineseVoice) {
        _ = text
        _ = voice
    }

    func stopSpeaking() {}

    func startListening() -> AsyncStream<String> {
        AsyncStream { continuation in
            continuation.finish()
        }
    }

    func stopListening() {}
}
