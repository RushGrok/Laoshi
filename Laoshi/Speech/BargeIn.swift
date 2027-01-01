import Foundation

enum ConversationPhase: String, Sendable, Equatable {
    case idle
    case listening
    case learnerSpeaking
    case generating
    case speaking
    case paused
}

enum BargeInAction: Sendable, Equatable {
    case none
    case stopSpeakingAndCancelGeneration
}

/// If the learner starts talking while Laoshi is speaking or generating,
/// stop playback and cancel the in-flight reply.
/// Fillers, coughs, and one-character noise do not count as an interruption.
enum BargeIn {
    static let minimumContentCharacters = 2
    static let sustainedSpeech: Duration = .milliseconds(400)

    static let fillers: Set<String> = [
        "嗯", "唔", "哦", "噢", "喔", "啊", "呃", "诶", "欸",
        "对", "對", "好", "好的",
        "uh", "um", "uhh", "umm", "er", "ah", "oh", "ok", "okay", "mm", "hmm"
    ]

    static func action(
        phase: ConversationPhase,
        heardSpeech: Bool,
        transcript: String,
        spokenText: String,
        speechDuration: Duration = .zero
    ) -> BargeInAction {
        guard heardSpeech else { return .none }
        guard phase == .speaking || phase == .generating else { return .none }
        if EchoFilter.isEcho(transcript, spoken: spokenText) {
            return .none
        }
        guard isRealInterruption(transcript, speechDuration: speechDuration) else {
            return .none
        }
        return .stopSpeakingAndCancelGeneration
    }

    static func isRealInterruption(_ transcript: String, speechDuration: Duration) -> Bool {
        let content = contentCharacters(in: transcript)
        guard !content.isEmpty else { return false }
        if content.count >= minimumContentCharacters {
            return true
        }
        return speechDuration >= sustainedSpeech
    }

    static func isFillerOnly(_ transcript: String) -> Bool {
        contentCharacters(in: transcript).isEmpty
            && !EchoFilter.normalize(transcript).isEmpty
    }

    static func contentCharacters(in transcript: String) -> String {
        var remaining = EchoFilter.normalize(transcript)
        let ordered = fillers.sorted { $0.count > $1.count }
        var stripped = true
        while stripped, !remaining.isEmpty {
            stripped = false
            for filler in ordered {
                if remaining == filler {
                    return ""
                }
                if remaining.hasPrefix(filler) {
                    remaining.removeFirst(filler.count)
                    stripped = true
                    break
                }
                if remaining.hasSuffix(filler) {
                    remaining.removeLast(filler.count)
                    stripped = true
                    break
                }
            }
        }
        return remaining
    }
}

enum EchoFilter {
    static func isEcho(_ heard: String, spoken: String) -> Bool {
        let incoming = normalize(heard)
        let playing = normalize(spoken)
        guard !incoming.isEmpty, !playing.isEmpty else { return false }
        if playing.contains(incoming) { return true }
        if incoming.contains(playing), incoming.count <= playing.count + 4 { return true }
        return similarity(incoming, playing) >= 0.82
    }

    static func normalize(_ text: String) -> String {
        text.lowercased()
            .unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) || (0x4E00...0x9FFF).contains($0.value) }
            .map(String.init)
            .joined()
    }

    private static func similarity(_ left: String, _ right: String) -> Double {
        if left == right { return 1 }
        let leftSet = Set(left)
        let rightSet = Set(right)
        let union = leftSet.union(rightSet)
        guard !union.isEmpty else { return 0 }
        return Double(leftSet.intersection(rightSet).count) / Double(union.count)
    }
}
