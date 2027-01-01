import Foundation

/// Pulls the hanzi and a coarse pattern out of a logged mistake.
enum MistakeLinker {
    static func relatedHanzi(text: String, correction: String, knownHanzi: [String] = []) -> [String] {
        var found: [String] = []
        var seen = Set<String>()

        func add(_ value: String) {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { return }
            found.append(trimmed)
        }

        for word in knownHanzi where !word.isEmpty {
            if text.contains(word) || correction.contains(word) {
                add(word)
            }
        }

        for run in cjkRuns(in: correction) {
            add(run)
        }
        for run in cjkRuns(in: text) where !correction.contains(run) {
            add(run)
        }
        return found
    }

    /// Coarse labels the teaching plan can mention. Unknown misses use `form`.
    static func pattern(text: String, correction: String) -> String {
        let said = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let fixed = correction.trimmingCharacters(in: .whitespacesAndNewlines)
        if said.contains("是"), fixed.contains("很") || fixed.contains("了") {
            return "shi-with-adjective"
        }
        if said.contains("的"), !fixed.contains("的") {
            return "extra-de"
        }
        if !said.contains("了"), fixed.contains("了") {
            return "missing-le"
        }
        if said.contains("吗"), !fixed.contains("吗") {
            return "extra-ma"
        }
        return "form"
    }

    static func cjkRuns(in text: String) -> [String] {
        var runs: [String] = []
        var current = ""
        for scalar in text.unicodeScalars {
            if (0x4E00...0x9FFF).contains(scalar.value) {
                current.unicodeScalars.append(scalar)
            } else if !current.isEmpty {
                runs.append(current)
                current = ""
            }
        }
        if !current.isEmpty {
            runs.append(current)
        }
        return runs
    }

    static func normalize(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "")
    }
}
