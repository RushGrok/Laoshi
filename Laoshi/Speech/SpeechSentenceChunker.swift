import Foundation

/// Local sentence splitter so raw tutor deltas can still be spoken
/// even when `speakableChunks()` is unavailable.
enum SpeechSentenceChunker {
    static let terminators = CharacterSet(charactersIn: "。！？!?.")

    static func sentences(in text: String) -> [String] {
        split(text).complete
    }

    static func split(_ text: String) -> (complete: [String], remainder: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ([], "") }

        var complete: [String] = []
        var current = ""
        for character in trimmed {
            current.append(character)
            if character.unicodeScalars.allSatisfy({ terminators.contains($0) }) {
                let sentence = current.trimmingCharacters(in: .whitespacesAndNewlines)
                if !sentence.isEmpty {
                    complete.append(sentence)
                }
                current = ""
            }
        }
        return (complete, current.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Newly completed sentences since `alreadySpoken` sentences were consumed.
    static func newlyCompleted(in text: String, alreadySpoken: Int) -> [String] {
        let complete = sentences(in: text)
        guard alreadySpoken < complete.count else { return [] }
        return Array(complete[alreadySpoken...])
    }
}
