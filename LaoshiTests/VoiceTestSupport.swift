import Foundation
@testable import Laoshi

@MainActor
final class MockSpeechPlayer: SpeechPlaying {
    var isSpeaking = false
    var spokenText = ""
    private(set) var spokenSegments: [SpokenSegment] = []
    private(set) var spokenVoices: [String] = []
    private(set) var stopCount = 0
    var holdSpeech = false

    func speak(_ segments: [SpokenSegment], chineseVoice: ChineseVoice, rate: Float) async {
        _ = rate
        spokenSegments.append(contentsOf: segments)
        spokenVoices.append(contentsOf: segments.map { segment in
            switch segment.language {
            case .chinese:
                chineseVoice.rawValue
            case .english:
                SpokenLanguage.english.rawValue
            }
        })
        spokenText = segments.last?.text ?? ""
        isSpeaking = true
        if holdSpeech {
            while isSpeaking {
                try? await Task.sleep(for: .milliseconds(10))
            }
        } else {
            isSpeaking = false
            spokenText = ""
        }
    }

    func stopSpeaking() {
        stopCount += 1
        isSpeaking = false
        spokenText = ""
    }
}

final class MockRecognitionStream: RecognitionStreaming, @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: AsyncStream<RecognitionEvent>.Continuation?

    func events() -> AsyncStream<RecognitionEvent> {
        AsyncStream { continuation in
            lock.lock()
            self.continuation = continuation
            lock.unlock()
        }
    }

    func start() async throws {}

    func stop() {
        lock.lock()
        continuation?.finish()
        continuation = nil
        lock.unlock()
    }

    func emit(_ event: RecognitionEvent) {
        lock.lock()
        let continuation = self.continuation
        lock.unlock()
        continuation?.yield(event)
    }
}
