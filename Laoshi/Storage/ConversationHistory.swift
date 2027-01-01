import Foundation
import SwiftData

/// One practice sitting. Turns cascade-delete with the session.
@Model
final class ConversationSession {
    #Index<ConversationSession>([\.startedAt])

    var startedAt: Date
    var endedAt: Date?
    var title: String
    @Relationship(deleteRule: .cascade, inverse: \ConversationTurn.session)
    var turns: [ConversationTurn]

    init(
        startedAt: Date = .now,
        endedAt: Date? = nil,
        title: String = "",
        turns: [ConversationTurn] = []
    ) {
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.title = title
        self.turns = turns
    }
}

/// One persisted chat line. `learnerText` is the recognized or typed utterance
/// on learner turns, and empty on Laoshi turns.
@Model
final class ConversationTurn {
    #Index<ConversationTurn>([\.date])

    var date: Date
    var speakerRaw: String
    var hanzi: String
    var pinyin: String
    var english: String
    var learnerText: String
    var session: ConversationSession?

    init(
        date: Date = .now,
        speaker: ChatSpeaker,
        hanzi: String,
        pinyin: String = "",
        english: String = "",
        learnerText: String = "",
        session: ConversationSession? = nil
    ) {
        self.date = date
        self.speakerRaw = speaker.rawValue
        self.hanzi = hanzi
        self.pinyin = pinyin
        self.english = english
        self.learnerText = learnerText
        self.session = session
    }

    var speaker: ChatSpeaker {
        ChatSpeaker(rawValue: speakerRaw) ?? .learner
    }
}
