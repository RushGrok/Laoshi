import Foundation

/// Language Voice should use for one spoken segment.
/// Matches the review API from sprint 9 so quiz lines can be spoken in order.
enum SpokenLanguage: String, Sendable, Equatable {
    case chinese = "zh-CN"
    case english = "en-US"
}

/// One spoken chunk. Voice speaks these in array order with the matching voice.
struct SpokenSegment: Sendable, Equatable {
    var language: SpokenLanguage
    var text: String

    /// Older call sites still read `kind`.
    var kind: SpokenLanguage { language }

    init(language: SpokenLanguage, text: String) {
        self.language = language
        self.text = text
    }

    init(text: String, kind: SpokenLanguage) {
        self.language = kind
        self.text = text
    }
}

/// Turns a speakable tutor chunk into TTS segments.
/// Beginners hear hanzi, then the matching English line.
enum SpokenReplyPlanner {
    static func segments(
        for chunk: SpeakableChunk,
        level: LearnerLevel
    ) -> [SpokenSegment] {
        segments(hanzi: chunk.hanzi, english: chunk.english, level: level)
    }

    static func segments(
        hanzi: String,
        english: String,
        level: LearnerLevel
    ) -> [SpokenSegment] {
        var result: [SpokenSegment] = []
        let chinese = hanzi.trimmingCharacters(in: .whitespacesAndNewlines)
        if !chinese.isEmpty {
            result.append(SpokenSegment(language: .chinese, text: chinese))
        }
        if level == .beginner {
            let gloss = english.trimmingCharacters(in: .whitespacesAndNewlines)
            if !gloss.isEmpty {
                result.append(SpokenSegment(language: .english, text: gloss))
            }
        }
        return result
    }

    static func segments(
        from result: TutorTurnResult,
        level: LearnerLevel
    ) -> [SpokenSegment] {
        let chunks = SpeakableChunker.chunks(hanzi: result.spokenHanzi, english: result.spokenEnglish)
        if chunks.isEmpty {
            return segments(hanzi: result.spokenHanzi, english: result.spokenEnglish, level: level)
        }
        return chunks.flatMap { segments(for: $0, level: level) }
    }

    static func rate(for level: LearnerLevel) -> Float {
        switch level {
        case .beginner:
            0.42
        case .intermediate:
            0.48
        case .advanced:
            0.52
        }
    }
}
