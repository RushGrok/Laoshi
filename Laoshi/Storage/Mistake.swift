import Foundation
import SwiftData

@Model
final class Mistake {
    var text: String
    var correction: String
    var date: Date

    init(text: String, correction: String, date: Date = .now) {
        self.text = text
        self.correction = correction
        self.date = date
    }
}
