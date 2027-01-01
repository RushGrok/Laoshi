import Foundation

/// Approximate Qwen2.5 token counts without shipping the tokenizer.
/// CJK characters count as one token; Latin text is about four characters per token.
enum TokenEstimator {
    static let imStart = "<|im_start|>"
    static let imEnd = "<|im_end|>"

    static func estimate(_ text: String) -> Int {
        guard !text.isEmpty else { return 0 }

        var tokens = 0
        var latinRun = 0

        func flushLatin() {
            guard latinRun > 0 else { return }
            tokens += max(1, (latinRun + 3) / 4)
            latinRun = 0
        }

        var remaining = text[...]
        while !remaining.isEmpty {
            if remaining.hasPrefix(imStart) {
                flushLatin()
                tokens += 1
                remaining = remaining.dropFirst(imStart.count)
                continue
            }
            if remaining.hasPrefix(imEnd) {
                flushLatin()
                tokens += 1
                remaining = remaining.dropFirst(imEnd.count)
                continue
            }

            let character = remaining.removeFirst()
            if isCJK(character) {
                flushLatin()
                tokens += 1
            } else if character.isASCII && (character.isLetter || character.isNumber || character == " ") {
                latinRun += 1
            } else if character.isNewline {
                flushLatin()
                tokens += 1
            } else if character.isASCII {
                flushLatin()
                tokens += 1
            } else {
                flushLatin()
                tokens += 1
            }
        }
        flushLatin()
        return tokens
    }

    private static func isCJK(_ character: Character) -> Bool {
        character.unicodeScalars.contains { scalar in
            switch scalar.value {
            case 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF,
                 0x20000...0x2A6DF, 0x2A700...0x2B73F, 0x2B740...0x2B81F,
                 0x2B820...0x2CEAF, 0x2CEB0...0x2EBEF:
                return true
            default:
                return false
            }
        }
    }
}
