import AVFoundation
import Foundation

enum VoiceCatalog {
    static func bestVoice(language: String) -> AVSpeechSynthesisVoice? {
        let voices = AVSpeechSynthesisVoice.speechVoices().filter {
            $0.language == language || $0.language.hasPrefix(language)
        }
        let ranked = voices.sorted { lhs, rhs in
            rank(lhs.quality) > rank(rhs.quality)
        }
        return ranked.first ?? AVSpeechSynthesisVoice(language: language)
    }

    static func qualityLabel(language: String) -> String {
        guard let voice = bestVoice(language: language) else {
            return "No \(language) voice is installed."
        }
        switch voice.quality {
        case .premium:
            return "\(voice.name) (Premium)"
        case .enhanced:
            return "\(voice.name) (Enhanced)"
        default:
            return "\(voice.name) (standard)"
        }
    }

    private static func rank(_ quality: AVSpeechSynthesisVoiceQuality) -> Int {
        switch quality {
        case .premium:
            3
        case .enhanced:
            2
        default:
            1
        }
    }
}

enum VoiceDownloadGuide {
    static let spokenContentPath =
        "Settings → Accessibility → Spoken Content → Voices → Chinese"

    static let readAndSpeakPath =
        "Settings → Accessibility → Read & Speak → Voices → Chinese"

    static var instructions: String {
        """
        For a clearer Chinese voice, open the iOS Settings app and go to \
        \(spokenContentPath) on iOS 18, or \(readAndSpeakPath) on iOS 26. \
        Download an Enhanced or Premium Mandarin voice for China mainland or Taiwan, \
        then return to Laoshi. The download stays on this device and works offline.
        """
    }
}
