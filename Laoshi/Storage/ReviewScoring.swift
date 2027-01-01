import Foundation

enum ReviewMatchKind: String, Sendable, Equatable {
    case hanzi
    case pinyin
    case miss
}

struct ReviewScore: Sendable, Equatable {
    var correct: Bool
    var matchKind: ReviewMatchKind
    var grade: SRSGrade
    var recognized: String
    var expectedHanzi: String
}

/// Scores recognized review answers. Hanzi match wins; tone-insensitive pinyin
/// is the fallback when ASR drops characters or returns latin.
enum ReviewScorer {
    static func score(
        recognized: String,
        expectedHanzi: String,
        expectedPinyin: String
    ) -> ReviewScore {
        let heard = recognized.trimmingCharacters(in: .whitespacesAndNewlines)
        let expected = expectedHanzi.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !heard.isEmpty, !expected.isEmpty else {
            return ReviewScore(
                correct: false,
                matchKind: .miss,
                grade: .again,
                recognized: heard,
                expectedHanzi: expected
            )
        }

        let heardHanzi = normalizeHanzi(heard)
        let expectedHanziNorm = normalizeHanzi(expected)
        if !heardHanzi.isEmpty, !expectedHanziNorm.isEmpty {
            if heardHanzi == expectedHanziNorm {
                return ReviewScore(
                    correct: true,
                    matchKind: .hanzi,
                    grade: .easy,
                    recognized: heard,
                    expectedHanzi: expected
                )
            }
            if heardHanzi.contains(expectedHanziNorm) {
                return ReviewScore(
                    correct: true,
                    matchKind: .hanzi,
                    grade: .good,
                    recognized: heard,
                    expectedHanzi: expected
                )
            }
        }

        let heardPinyin = normalizePinyin(heard)
        let expectedPinyinNorm = normalizePinyin(
            expectedPinyin.isEmpty ? PinyinGenerator.pinyin(for: expected) : expectedPinyin
        )
        let generatedHeard = normalizePinyin(PinyinGenerator.pinyin(for: heard))
        if !expectedPinyinNorm.isEmpty {
            if heardPinyin == expectedPinyinNorm || generatedHeard == expectedPinyinNorm {
                return ReviewScore(
                    correct: true,
                    matchKind: .pinyin,
                    grade: .hard,
                    recognized: heard,
                    expectedHanzi: expected
                )
            }
            if heardPinyin.contains(expectedPinyinNorm) || generatedHeard.contains(expectedPinyinNorm) {
                return ReviewScore(
                    correct: true,
                    matchKind: .pinyin,
                    grade: .hard,
                    recognized: heard,
                    expectedHanzi: expected
                )
            }
        }

        return ReviewScore(
            correct: false,
            matchKind: .miss,
            grade: .again,
            recognized: heard,
            expectedHanzi: expected
        )
    }

    static func normalizeHanzi(_ text: String) -> String {
        let simplified = ScriptConverter.convert(text, to: .simplified)
        return String(simplified.unicodeScalars.filter { (0x4E00...0x9FFF).contains($0.value) })
    }

    /// Lowercased latin with tone marks, tone digits, spaces, and punctuation removed.
    static func normalizePinyin(_ text: String) -> String {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        let mapped = folded.replacingOccurrences(of: "v", with: "u")
            .replacingOccurrences(of: "ü", with: "u")
        return String(mapped.unicodeScalars.filter { CharacterSet.letters.contains($0) }).lowercased()
    }
}

/// Detects spoken or typed review commands.
enum ReviewCue {
    static func isStart(_ utterance: String) -> Bool {
        let text = compact(utterance)
        let starts = [
            "letsreview",
            "let'sreview",
            "review",
            "startreview",
            "复习",
            "我们复习",
            "开始复习",
            "来复习",
            "复习一下"
        ]
        return starts.contains(text) || text.contains("复习")
    }

    static func isStop(_ utterance: String) -> Bool {
        let text = compact(utterance)
        let stops = [
            "stop",
            "stopreview",
            "done",
            "结束",
            "结束复习",
            "不复习了",
            "停止复习",
            "停下"
        ]
        return stops.contains(text)
    }

    private static func compact(_ utterance: String) -> String {
        utterance
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "’", with: "")
            .replacingOccurrences(of: "。", with: "")
            .replacingOccurrences(of: "！", with: "")
            .replacingOccurrences(of: "!", with: "")
            .replacingOccurrences(of: ".", with: "")
    }
}
