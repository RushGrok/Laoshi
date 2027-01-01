import Foundation

struct SpokenSegment: Sendable, Equatable {
    enum Kind: Sendable, Equatable {
        case chinese
        case english
    }

    var text: String
    var kind: Kind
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
            result.append(SpokenSegment(text: chinese, kind: .chinese))
        }
        if level == .beginner {
            let gloss = english.trimmingCharacters(in: .whitespacesAndNewlines)
            if !gloss.isEmpty {
                result.append(SpokenSegment(text: gloss, kind: .english))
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
