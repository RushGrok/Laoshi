import AVFoundation
import Foundation

@MainActor
protocol SpeechPlaying: AnyObject {
    var isSpeaking: Bool { get }
    var spokenText: String { get }
    func speak(_ segments: [SpokenSegment], chineseVoice: ChineseVoice, rate: Float) async
    func stopSpeaking()
}

/// Queues AVSpeechSynthesizer utterances and reports when the queue drains.
@MainActor
final class TutorSpeechSynthesizer: NSObject, SpeechPlaying, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private var speaking = false
    private var currentText = ""
    private var pending = 0
    private var finishWaiters: [CheckedContinuation<Void, Never>] = []

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    var isSpeaking: Bool { speaking }

    var spokenText: String { currentText }

    func speak(_ segments: [SpokenSegment], chineseVoice: ChineseVoice, rate: Float) async {
        let usable = segments.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !usable.isEmpty else { return }

        for segment in usable {
            let utterance = AVSpeechUtterance(string: segment.text)
            utterance.rate = rate
            utterance.pitchMultiplier = 1.0
            utterance.preUtteranceDelay = 0.02
            utterance.postUtteranceDelay = 0.04
            switch segment.language {
            case .chinese:
                utterance.voice = VoiceCatalog.bestVoice(language: chineseVoice.rawValue)
                    ?? VoiceCatalog.bestVoice(language: SpokenLanguage.chinese.rawValue)
            case .english:
                utterance.voice = VoiceCatalog.bestVoice(language: SpokenLanguage.english.rawValue)
            }
            pending += 1
            currentText = segment.text
            speaking = true
            synthesizer.speak(utterance)
        }

        await withCheckedContinuation { continuation in
            if pending == 0, !synthesizer.isSpeaking {
                speaking = false
                continuation.resume()
            } else {
                finishWaiters.append(continuation)
            }
        }
    }

    func stopSpeaking() {
        synthesizer.stopSpeaking(at: .immediate)
        pending = 0
        speaking = false
        currentText = ""
        let waiters = finishWaiters
        finishWaiters.removeAll()
        for waiter in waiters {
            waiter.resume()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        let spoken = utterance.speechString
        Task { @MainActor in
            self.speaking = true
            self.currentText = spoken
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            self.completeOne()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in
            self.completeOne()
        }
    }

    private func completeOne() {
        pending = max(0, pending - 1)
        if pending == 0, !synthesizer.isSpeaking {
            speaking = false
            currentText = ""
            let waiters = finishWaiters
            finishWaiters.removeAll()
            for waiter in waiters {
                waiter.resume()
            }
        }
    }
}
