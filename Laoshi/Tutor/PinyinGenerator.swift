import Foundation

/// Phrase-level pinyin replacements for polyphones and tone sandhi.
/// Sprint 8 fills this table. It stays empty in sprint 5 so the system
/// transform is the default path, with a single hook for later overrides.
enum PinyinOverrideTable {
    /// Hanzi phrase -> pinyin with tone marks.
    static let entries: [String: String] = [:]

    static func pinyin(overriding generated: String, for hanzi: String) -> String {
        if let exact = entries[hanzi] {
            return exact
        }
        guard !entries.isEmpty else { return generated }

        var result = generated
        let phrases = entries.keys.sorted { $0.count > $1.count }
        for phrase in phrases {
            guard hanzi.contains(phrase), let override = entries[phrase] else { continue }
            let generatedPhrase = latin(from: phrase)
            if !generatedPhrase.isEmpty {
                result = result.replacingOccurrences(of: generatedPhrase, with: override)
            }
        }
        return result
    }

    static func latin(from hanzi: String) -> String {
        hanzi.applyingTransform(.mandarinToLatin, reverse: false) ?? hanzi
    }
}

/// On-device pinyin. The language model is not trusted for tone marks.
enum PinyinGenerator {
    static func pinyin(for hanzi: String) -> String {
        let trimmed = hanzi.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        let generated = PinyinOverrideTable.latin(from: trimmed)
        let overridden = PinyinOverrideTable.pinyin(overriding: generated, for: trimmed)
        return formatForCaption(overridden)
    }

    /// Capitalize sentence starts so captions stay readable: "Nǐ hǎo!"
    static func formatForCaption(_ pinyin: String) -> String {
        var result = ""
        var capitalizeNext = true
        for character in pinyin {
            if capitalizeNext, character.isLetter {
                result.append(contentsOf: character.uppercased())
                capitalizeNext = false
            } else {
                result.append(character)
            }
            if ".!?。！？".contains(character) {
                capitalizeNext = true
            }
        }
        return result
    }
}
