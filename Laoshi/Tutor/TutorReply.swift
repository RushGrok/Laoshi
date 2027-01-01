import Foundation

/// Parsed tutor reply. After `TutorReplyPostProcessor`, `hanzi`, `pinyin`, and
/// `english` map onto ChatMessage from sprint 4. Parser pinyin is only a
/// fallback hint; generated pinyin wins in post-processing.
struct TutorReply: Sendable, Equatable {
    var hanzi: String
    var pinyin: String
    var english: String
    /// Modeled correct form when the learner erred.
    var correction: String
    /// One-line explanation of the correction.
    var note: String
    /// True when the parser had to recover from off-format model text.
    var usedFallback: Bool

    init(
        hanzi: String,
        pinyin: String = "",
        english: String = "",
        correction: String = "",
        note: String = "",
        usedFallback: Bool = false
    ) {
        self.hanzi = hanzi
        self.pinyin = pinyin
        self.english = english
        self.correction = correction
        self.note = note
        self.usedFallback = usedFallback
    }

    /// Caption fields for the chat bubble / engine.
    var captionHanzi: String { hanzi }
    var captionPinyin: String { pinyin }
    var captionEnglish: String { english }
}

/// Tagged-line format a 0.5B model can follow more reliably than JSON.
enum TutorReplyFormat {
    static let hanziTag = "HANZI:"
    static let pinyinTag = "PINYIN:"
    static let englishTag = "ENGLISH:"
    static let correctionTag = "FIX:"
    static let noteTag = "NOTE:"

    static func render(_ reply: TutorReply, level: LearnerLevel = .beginner) -> String {
        var lines = ["HANZI: \(reply.hanzi)"]
        switch level {
        case .beginner:
            lines.append("ENGLISH: \(reply.english)")
        case .intermediate:
            if !reply.english.isEmpty {
                lines.append("ENGLISH: \(reply.english)")
            }
        case .advanced:
            break
        }
        if !reply.correction.isEmpty {
            lines.append("FIX: \(reply.correction)")
        }
        if !reply.note.isEmpty {
            lines.append("NOTE: \(reply.note)")
        }
        return lines.joined(separator: "\n")
    }
}

/// Tolerant parser for tagged lines, light JSON, and off-format fallbacks.
enum TutorReplyParser {
    static func parse(_ raw: String) -> TutorReply {
        let text = stripChatTemplate(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            return TutorReply(hanzi: "", usedFallback: true)
        }
        let cleaned = TruncatedReply.droppingIncompleteTagTail(text)

        if let tagged = parseTagged(cleaned) {
            return TruncatedReply.completing(tagged, raw: cleaned)
        }
        if let json = parseJSON(cleaned) {
            return json
        }
        if let xml = parseXML(cleaned) {
            return xml
        }
        return fallback(from: cleaned)
    }

    private static func parseTagged(_ text: String) -> TutorReply? {
        var hanzi = ""
        var pinyin = ""
        var english = ""
        var correction = ""
        var note = ""
        var sawTag = false
        var current: Field?

        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }

            if let (field, value) = taggedField(in: line) {
                sawTag = true
                current = field
                assign(field, value: value, hanzi: &hanzi, pinyin: &pinyin, english: &english, correction: &correction, note: &note)
            } else if TruncatedReply.isIncompleteTag(line) {
                continue
            } else if let current {
                append(line, to: current, hanzi: &hanzi, pinyin: &pinyin, english: &english, correction: &correction, note: &note)
            }
        }

        guard sawTag, !hanzi.isEmpty else { return nil }
        return TutorReply(
            hanzi: hanzi,
            pinyin: pinyin,
            english: english,
            correction: correction,
            note: note,
            usedFallback: false
        )
    }

    private static func parseJSON(_ text: String) -> TutorReply? {
        guard let start = text.firstIndex(of: "{"),
              let end = text.lastIndex(of: "}"),
              start < end
        else { return nil }

        let slice = String(text[start...end])
        guard let data = slice.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }

        let hanzi = stringValue(object, keys: ["hanzi", "HANZI", "chinese", "zh"])
        guard !hanzi.isEmpty else { return nil }
        return TutorReply(
            hanzi: hanzi,
            pinyin: stringValue(object, keys: ["pinyin", "PINYIN", "py"]),
            english: stringValue(object, keys: ["english", "ENGLISH", "en", "translation"]),
            correction: stringValue(object, keys: ["fix", "FIX", "correction"]),
            note: stringValue(object, keys: ["note", "NOTE", "explain"]),
            usedFallback: false
        )
    }

    private static func parseXML(_ text: String) -> TutorReply? {
        let hanzi = xmlValue(text, tag: "hanzi")
        guard !hanzi.isEmpty else { return nil }
        return TutorReply(
            hanzi: hanzi,
            pinyin: xmlValue(text, tag: "pinyin"),
            english: xmlValue(text, tag: "english"),
            correction: xmlValue(text, tag: "fix"),
            note: xmlValue(text, tag: "note"),
            usedFallback: false
        )
    }

    /// When the model ignores the format, keep the Chinese (or the whole text)
    /// in hanzi so the caption still shows something usable.
    static func fallback(from text: String) -> TutorReply {
        let cleaned = text
            .replacingOccurrences(of: "<|im_end|>", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let lines = cleaned
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespaces) }

        let chineseLines = lines.filter(containsHanzi)
        let latinLines = lines.filter { !containsHanzi($0) && $0.rangeOfCharacter(from: .letters) != nil }

        let hanzi: String
        if !chineseLines.isEmpty {
            hanzi = chineseLines.joined()
        } else {
            hanzi = cleaned
        }

        var pinyin = ""
        var english = ""
        for line in latinLines {
            if looksLikePinyin(line), pinyin.isEmpty {
                pinyin = line
            } else if english.isEmpty {
                english = line
            }
        }

        return TutorReply(
            hanzi: hanzi,
            pinyin: pinyin,
            english: english,
            usedFallback: true
        )
    }

    private enum Field {
        case hanzi, pinyin, english, correction, note
    }

    static func taggedFieldForTruncation(_ line: String) -> Bool {
        taggedField(in: line) != nil
    }

    private static func taggedField(in line: String) -> (Field, String)? {
        let aliases: [(Field, [String])] = [
            (.hanzi, ["hanzi", "汉字", "漢字", "chinese", "zh"]),
            (.pinyin, ["pinyin", "拼音", "py"]),
            (.english, ["english", "英文", "英语", "英語", "en"]),
            (.correction, ["fix", "correct", "correction", "改正"]),
            (.note, ["note", "explain", "why", "说明", "說明"])
        ]

        let lowered = line.lowercased()
        for (field, names) in aliases {
            for name in names {
                let prefix = name + ":"
                if lowered.hasPrefix(prefix) {
                    let value = String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                    return (field, value)
                }
                let fullwidth = name + "："
                if lowered.hasPrefix(fullwidth) {
                    let value = String(line.dropFirst(fullwidth.count)).trimmingCharacters(in: .whitespaces)
                    return (field, value)
                }
            }
        }
        return nil
    }

    private static func assign(
        _ field: Field,
        value: String,
        hanzi: inout String,
        pinyin: inout String,
        english: inout String,
        correction: inout String,
        note: inout String
    ) {
        switch field {
        case .hanzi: hanzi = value
        case .pinyin: pinyin = value
        case .english: english = value
        case .correction: correction = value
        case .note: note = value
        }
    }

    private static func append(
        _ line: String,
        to field: Field,
        hanzi: inout String,
        pinyin: inout String,
        english: inout String,
        correction: inout String,
        note: inout String
    ) {
        switch field {
        case .hanzi: hanzi = join(hanzi, line)
        case .pinyin: pinyin = join(pinyin, line)
        case .english: english = join(english, line)
        case .correction: correction = join(correction, line)
        case .note: note = join(note, line)
        }
    }

    private static func join(_ existing: String, _ line: String) -> String {
        existing.isEmpty ? line : existing + " " + line
    }

    private static func stringValue(_ object: [String: Any], keys: [String]) -> String {
        for key in keys {
            if let value = object[key] as? String {
                return value.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return ""
    }

    private static func xmlValue(_ text: String, tag: String) -> String {
        let pattern = "<\(tag)>(.*?)</\(tag)>"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
            return ""
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range),
              match.numberOfRanges >= 2,
              let valueRange = Range(match.range(at: 1), in: text)
        else { return "" }
        return String(text[valueRange]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func stripChatTemplate(_ raw: String) -> String {
        var text = raw
        if let range = text.range(of: "<|im_start|>assistant") {
            text = String(text[range.upperBound...])
        }
        text = text.replacingOccurrences(of: "<|im_start|>assistant", with: "")
        text = text.replacingOccurrences(of: "<|im_end|>", with: "")
        text = text.replacingOccurrences(of: "<|im_start|>", with: "")
        return text
    }

    private static func containsHanzi(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value)
        }
    }

    private static func looksLikePinyin(_ text: String) -> Bool {
        let marks = CharacterSet(charactersIn: "āáǎàēéěèīíǐìōóǒòūúǔùǖǘǚǜüĀÁǍÀĒÉĚÈĪÍǏÌŌÓǑÒŪÚǓÙǕǗǙǛÜ")
        if text.rangeOfCharacter(from: marks) != nil {
            return true
        }
        let tokens = text.split(whereSeparator: { $0.isWhitespace || $0.isPunctuation })
        guard !tokens.isEmpty else { return false }
        let numbered = tokens.filter { token in
            token.last?.isNumber == true && token.dropLast().allSatisfy(\.isLetter)
        }
        return numbered.count * 2 >= tokens.count
    }
}

/// Makes a max-token cutoff safe to parse and speak.
enum TruncatedReply {
    private static let tagNames = [
        "HANZI:", "ENGLISH:", "FIX:", "NOTE:", "PINYIN:",
        "汉字:", "漢字:", "拼音:", "英文:", "英语:", "英語:"
    ]

    static func droppingIncompleteTagTail(_ text: String) -> String {
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        while let last = lines.last {
            let trimmed = last.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                lines.removeLast()
                continue
            }
            if isIncompleteTag(trimmed) {
                lines.removeLast()
                continue
            }
            break
        }
        return lines.joined(separator: "\n")
    }

    static func isIncompleteTag(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !trimmed.contains(":"), !trimmed.contains("：") else { return false }
        let upper = trimmed.uppercased()
        return tagNames.contains { tag in
            let name = tag.dropLast().uppercased()
            return name.hasPrefix(upper) || upper.hasPrefix(name)
        }
    }

    static func looksTruncated(_ raw: String) -> Bool {
        let lines = raw
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard let last = lines.last else { return false }
        if isIncompleteTag(last) { return true }
        if !TutorReplyParser.taggedFieldForTruncation(last) {
            return !endsWithTerminator(last)
        }
        let value = taggedValue(last)
        if value.isEmpty { return true }
        // A finished short line such as "Hi" is not truncated. A cut reply
        // usually finishes one sentence and then stops mid-way through the next.
        return !endsWithTerminator(value) && containsTerminator(value)
    }

    static func completing(_ reply: TutorReply, raw: String) -> TutorReply {
        let truncated = looksTruncated(raw)
        var next = reply
        next.hanzi = spoken(reply.hanzi, truncated: truncated)
        next.english = spoken(reply.english, truncated: truncated)
        next.correction = spoken(reply.correction, truncated: truncated)
        next.note = spoken(reply.note, truncated: truncated)
        if next.hanzi.isEmpty {
            next.hanzi = reply.hanzi
        }
        return next
    }

    /// Keep complete sentences. A truncated tail is dropped when a full sentence exists.
    static func spoken(_ text: String, truncated: Bool) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let parts = SpeechSentenceChunker.split(trimmed)
        if truncated, !parts.complete.isEmpty {
            return parts.complete.joined()
        }
        if truncated, looksLikeCutWord(parts.remainder) {
            return parts.complete.joined()
        }
        return trimmed
    }

    private static func taggedValue(_ line: String) -> String {
        if let index = line.firstIndex(of: ":") ?? line.firstIndex(of: "：") {
            return String(line[line.index(after: index)...]).trimmingCharacters(in: .whitespaces)
        }
        return line
    }

    private static func endsWithTerminator(_ text: String) -> Bool {
        guard let last = text.trimmingCharacters(in: .whitespacesAndNewlines).last else { return false }
        return "。！？!?.".contains(last)
    }

    private static func containsTerminator(_ text: String) -> Bool {
        text.contains { "。！？!?.".contains($0) }
    }

    private static func looksLikeCutWord(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = trimmed.last else { return false }
        if isIncompleteTag(trimmed) { return true }
        return last.isLetter && last.isASCII && !endsWithTerminator(trimmed)
    }
}
