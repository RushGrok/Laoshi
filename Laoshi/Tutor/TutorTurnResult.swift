import Foundation

/// One speakable sentence emitted while a tutor reply is still streaming
/// or just as it finishes. Speech can read these without parsing tags.
struct SpeakableChunk: Sendable, Equatable {
    var hanzi: String
    /// Matching English sentence at beginner level. Empty when English is not ready.
    var english: String
    var index: Int
}

/// Final parsed tutor turn. Speech can read `spokenHanzi` and `spokenEnglish`
/// without parsing model tags. Display uses the same fields plus pinyin.
struct TutorTurnResult: Sendable, Equatable {
    var learnerText: String
    /// Parsed hanzi, ready to show or speak.
    var spokenHanzi: String
    /// English gloss, ready to show or speak.
    var spokenEnglish: String
    var pinyin: String
    var fix: String
    var note: String
    var cancelled: Bool
    var message: ChatMessage
}

/// Result of `handleLearnerUtterance`. Voice should drop `.ignored` silently.
enum LearnerTurnOutcome: Sendable, Equatable {
    /// AttentionGate decided the learner was not addressing Laoshi.
    case ignored
    /// Empty text, or a turn is already generating.
    case skipped
    case completed(TutorTurnResult)
    case cancelled(TutorTurnResult?)
}

/// Splits tutor Chinese and English into speakable sentences.
enum SpeakableChunker {
    static func sentences(in text: String) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var sentences: [String] = []
        var current = ""
        for character in trimmed {
            current.append(character)
            if "。！？!?".contains(character) {
                let sentence = current.trimmingCharacters(in: .whitespacesAndNewlines)
                if !sentence.isEmpty {
                    sentences.append(sentence)
                }
                current = ""
            }
        }
        let tail = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty {
            sentences.append(tail)
        }
        return sentences
    }

    static func chunks(hanzi: String, english: String) -> [SpeakableChunk] {
        let hanziSentences = sentences(in: hanzi)
        let englishSentences = sentences(in: english)
        return hanziSentences.enumerated().map { index, sentence in
            let matchedEnglish: String
            if englishSentences.count == hanziSentences.count {
                matchedEnglish = englishSentences[index]
            } else if englishSentences.indices.contains(index) {
                matchedEnglish = englishSentences[index]
            } else {
                matchedEnglish = english
            }
            return SpeakableChunk(hanzi: sentence, english: matchedEnglish, index: index)
        }
    }
}
