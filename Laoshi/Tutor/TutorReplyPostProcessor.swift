import Foundation

/// Caption fields ready for ChatMessage.hanzi / .pinyin / .english.
struct TutorCaption: Sendable, Equatable {
    var hanzi: String
    var pinyin: String
    var english: String
}

/// Turns a parsed model reply into the caption the UI should show.
/// Script and pinyin are produced on device. Model pinyin is ignored.
enum TutorReplyPostProcessor {
    static func finalize(
        _ reply: TutorReply,
        script: ChineseScript = .default
    ) -> TutorReply {
        var result = reply
        result.hanzi = ScriptConverter.convert(reply.hanzi, to: script)
        if !reply.correction.isEmpty {
            result.correction = ScriptConverter.convert(reply.correction, to: script)
        }
        result.pinyin = PinyinGenerator.pinyin(for: result.hanzi)
        return result
    }

    static func caption(
        from reply: TutorReply,
        script: ChineseScript = .default
    ) -> TutorCaption {
        let final = finalize(reply, script: script)
        return TutorCaption(
            hanzi: final.hanzi,
            pinyin: final.pinyin,
            english: final.english
        )
    }

    /// Parse raw model text, then apply script conversion and generated pinyin.
    static func caption(
        parsing raw: String,
        script: ChineseScript = .default
    ) -> TutorCaption {
        caption(from: TutorReplyParser.parse(raw), script: script)
    }
}
