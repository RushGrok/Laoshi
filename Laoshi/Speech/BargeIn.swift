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
enum BargeIn {
    static func action(
        phase: ConversationPhase,
        heardSpeech: Bool,
        transcript: String,
        spokenText: String
    ) -> BargeInAction {
        guard heardSpeech else { return .none }
        guard phase == .speaking || phase == .generating else { return .none }
        if EchoFilter.isEcho(transcript, spoken: spokenText) {
            return .none
        }
        return .stopSpeakingAndCancelGeneration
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
