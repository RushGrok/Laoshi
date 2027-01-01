import Foundation
import SwiftData

@Model
final class Mistake {
    #Index<Mistake>([\.date], [\.resolved], [\.repeatCount])

    var text: String
    var correction: String
    var date: Date
    /// Comma-separated hanzi this mistake involves, usually from the correction.
    var relatedHanzi: String = ""
    /// Short pattern label, for example `shi-with-adjective`.
    var pattern: String = ""
    /// How many times this same miss has been logged.
    var repeatCount: Int = 1
    /// True after the learner later produces the correction.
    var resolved: Bool = false
    var resolvedAt: Date?

    init(
        text: String,
        correction: String,
        date: Date = .now,
        relatedHanzi: String = "",
        pattern: String = "",
        repeatCount: Int = 1,
        resolved: Bool = false,
        resolvedAt: Date? = nil
    ) {
        self.text = text
        self.correction = correction
        self.date = date
        self.relatedHanzi = relatedHanzi
        self.pattern = pattern
        self.repeatCount = repeatCount
        self.resolved = resolved
        self.resolvedAt = resolvedAt
    }

    var relatedHanziList: [String] {
        relatedHanzi
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}
