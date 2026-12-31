import Foundation

enum SpeechLanguage: String, CaseIterable, Sendable, Identifiable {
    case mandarin
    case english

    var id: String { rawValue }

    var localeIdentifier: String {
        switch self {
        case .mandarin:
            "zh-CN"
        case .english:
            "en-US"
        }
    }

    var displayName: String {
        switch self {
        case .mandarin:
            "中文"
        case .english:
            "English"
        }
    }

    var accessibilityName: String {
        switch self {
        case .mandarin:
            "Mandarin Chinese"
        case .english:
            "English"
        }
    }
}

enum ChineseVoice: String, CaseIterable, Sendable {
    case mainland = "zh-CN"
    case taiwan = "zh-TW"
}

struct SpokenSegment: Sendable, Equatable {
    enum Kind: Sendable, Equatable {
        case chinese
        case english
    }

    var text: String
    var kind: Kind
}

enum SpeechTextSplitter {
    /// Splits a tutor reply so Chinese is spoken with a Mandarin voice and English glosses with an English voice.
    static func segments(in text: String) -> [SpokenSegment] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var segments: [SpokenSegment] = []
        var current = ""
        var currentKind: SpokenSegment.Kind?

        func flush() {
            let piece = current.trimmingCharacters(in: .whitespacesAndNewlines)
            if let currentKind, !piece.isEmpty {
                if let last = segments.last, last.kind == currentKind {
                    segments[segments.count - 1].text += " " + piece
                } else {
                    segments.append(SpokenSegment(text: piece, kind: currentKind))
                }
            }
            current = ""
        }

        for scalar in trimmed.unicodeScalars {
            let kind = classify(scalar)
            if kind == nil {
                current.unicodeScalars.append(scalar)
                continue
            }
            if currentKind == nil {
                currentKind = kind
            } else if kind != currentKind {
                flush()
                currentKind = kind
            }
            current.unicodeScalars.append(scalar)
        }
        flush()

        if segments.isEmpty {
            return [SpokenSegment(text: trimmed, kind: containsChinese(trimmed) ? .chinese : .english)]
        }
        return segments
    }

    static func containsChinese(_ text: String) -> Bool {
        text.unicodeScalars.contains { isChinese($0) }
    }

    private static func classify(_ scalar: Unicode.Scalar) -> SpokenSegment.Kind? {
        if isChinese(scalar) {
            return .chinese
        }
        if CharacterSet.letters.contains(scalar) {
            return .english
        }
        return nil
    }

    private static func isChinese(_ scalar: Unicode.Scalar) -> Bool {
        (0x4E00...0x9FFF).contains(scalar.value)
            || (0x3400...0x4DBF).contains(scalar.value)
            || (0xF900...0xFAFF).contains(scalar.value)
    }
}

enum TutorReplyParser {
    struct ParsedReply: Equatable {
        var hanzi: String
        var pinyin: String
        var english: String
        var raw: String
    }

    static func parse(_ text: String) -> ParsedReply {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var hanzi = ""
        var pinyin = ""
        var english = ""

        for line in lines {
            let lowered = line.lowercased()
            if lowered.hasPrefix("pinyin") || lowered.hasPrefix("拼音") {
                pinyin = stripLabel(line)
            } else if lowered.hasPrefix("english") || lowered.hasPrefix("translation") || lowered.hasPrefix("英文") {
                english = stripLabel(line)
            } else if SpeechTextSplitter.containsChinese(line), hanzi.isEmpty {
                hanzi = stripLabel(line)
            } else if looksLikePinyin(line), pinyin.isEmpty {
                pinyin = line
            } else if english.isEmpty, !SpeechTextSplitter.containsChinese(line) {
                english = line
            }
        }

        if hanzi.isEmpty {
            hanzi = lines.first(where: SpeechTextSplitter.containsChinese) ?? raw
        }
        if english.isEmpty {
            english = lines.last(where: { !SpeechTextSplitter.containsChinese($0) && !looksLikePinyin($0) }) ?? ""
        }

        return ParsedReply(hanzi: hanzi, pinyin: pinyin, english: english, raw: raw)
    }

    private static func stripLabel(_ line: String) -> String {
        if let index = line.firstIndex(of: ":") {
            return String(line[line.index(after: index)...]).trimmingCharacters(in: .whitespaces)
        }
        if let index = line.firstIndex(of: "：") {
            return String(line[line.index(after: index)...]).trimmingCharacters(in: .whitespaces)
        }
        return line
    }

    private static func looksLikePinyin(_ line: String) -> Bool {
        let marks = CharacterSet(charactersIn: "āáǎàēéěèīíǐìōóǒòūúǔùǖǘǚǜüĀÁǍÀĒÉĚÈĪÍǏÌŌÓǑÒŪÚǓÙǕǗǙǛÜ")
        return line.rangeOfCharacter(from: marks) != nil && !SpeechTextSplitter.containsChinese(line)
    }
}
