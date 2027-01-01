import Foundation

enum ChatSpeaker: String, Sendable, Equatable {
    case learner
    case laoshi
}

/// One transcript turn. Laoshi lines stay split so LearnerLevel can later
/// show or hide pinyin and English without reparsing a combined caption.
struct ChatMessage: Identifiable, Equatable, Sendable {
    let id: UUID
    let speaker: ChatSpeaker
    var hanzi: String
    var pinyin: String
    var english: String
    /// Modeled correct form when the learner erred. Empty on ordinary turns.
    var correction: String
    /// One-line explanation of the correction.
    var note: String

    init(
        id: UUID = UUID(),
        speaker: ChatSpeaker,
        hanzi: String,
        pinyin: String = "",
        english: String = "",
        correction: String = "",
        note: String = ""
    ) {
        self.id = id
        self.speaker = speaker
        self.hanzi = hanzi
        self.pinyin = pinyin
        self.english = english
        self.correction = correction
        self.note = note
    }
}

/// Beginner captions for the mock runtime. Real pinyin arrives in a later sprint.
enum BeginnerCaption {
    static func annotate(_ hanzi: String) -> (pinyin: String, english: String) {
        canned[hanzi] ?? ("", "")
    }

    private static let canned: [String: (String, String)] = [
        "你好！": ("Nǐ hǎo!", "Hi!"),
        "你好！我是你的中文老师。今天我们慢慢说，好吗？": (
            "Nǐ hǎo! Wǒ shì nǐ de Zhōngwén lǎoshī. Jīntiān wǒmen màn man shuō, hǎo ma?",
            "Hi! I'm your Chinese teacher. Let's speak slowly today, OK?"
        ),
        "很好！请再说一次，好吗？": (
            "Hěn hǎo! Qǐng zài shuō yí cì, hǎo ma?",
            "Very good! Please say it again, OK?"
        ),
        "我听懂了。我们继续练习吧。你想说什么？": (
            "Wǒ tīng dǒng le. Wǒmen jìxù liànxí ba. Nǐ xiǎng shuō shénme?",
            "I understood. Let's keep practicing. What do you want to say?"
        ),
        "没关系，慢慢来。请跟我读：你好。": (
            "Méi guānxi, màn man lái. Qǐng gēn wǒ dú: nǐ hǎo.",
            "It's OK, take it slowly. Please read after me: hello."
        )
    ]
}
