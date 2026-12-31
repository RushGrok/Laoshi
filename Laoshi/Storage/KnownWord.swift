import Foundation
import SwiftData

@Model
final class KnownWord {
    @Attribute(.unique) var hanzi: String
    var pinyin: String
    var english: String
    var timesSeen: Int
    var timesCorrect: Int
    var lastSeen: Date

    init(
        hanzi: String,
        pinyin: String,
        english: String,
        timesSeen: Int = 0,
        timesCorrect: Int = 0,
        lastSeen: Date = .now
    ) {
        self.hanzi = hanzi
        self.pinyin = pinyin
        self.english = english
        self.timesSeen = timesSeen
        self.timesCorrect = timesCorrect
        self.lastSeen = lastSeen
    }
}
