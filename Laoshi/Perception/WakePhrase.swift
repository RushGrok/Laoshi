import Foundation

/// Explicit address that always reaches the tutor, even during a side conversation.
enum WakePhrase {
    static func matches(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if trimmed.contains("老师") || trimmed.contains("老師") {
            return true
        }
        let folded = trimmed.lowercased()
        return folded.range(of: #"\blaoshi\b"#, options: .regularExpression) != nil
    }
}
