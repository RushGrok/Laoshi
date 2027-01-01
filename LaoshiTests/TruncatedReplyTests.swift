import Testing
@testable import Laoshi

struct TruncatedReplyTests {
    @Test func truncatedTaggedOutputParsesAtEachThermalCap() {
        for cap in [
            ThermalPowerPolicy.nominalMaxTokens,
            ThermalPowerPolicy.constrainedMaxTokens,
            ThermalPowerPolicy.criticalMaxTokens
        ] {
            let raw = Self.truncatedReply(maxTokens: cap)
            let reply = TutorReplyParser.parse(raw)
            let spokenHanzi = TruncatedReply.spoken(reply.hanzi, truncated: true)
            let chunks = SpeakableChunker.chunks(hanzi: spokenHanzi, english: reply.english)

            #expect(!reply.hanzi.contains("HANZI"))
            #expect(!reply.hanzi.contains("ENGL"))
            #expect(!reply.hanzi.contains("FIX"))
            #expect(!spokenHanzi.contains("HANZI"))
            #expect(!spokenHanzi.isEmpty)
            #expect(Self.endsOnCompleteSegment(spokenHanzi))
            #expect(chunks.allSatisfy { Self.endsOnCompleteSegment($0.hanzi) || !$0.hanzi.contains(" ") })
            #expect(TokenEstimator.estimate(raw) <= cap)
        }
    }

    @Test func midTagCutoffDoesNotLeakIntoHanzi() {
        let raw = """
        HANZI: 你好！今天我们慢慢说。
        ENGL
        """
        let reply = TutorReplyParser.parse(raw)
        #expect(reply.hanzi == "你好！今天我们慢慢说。")
        #expect(!reply.hanzi.contains("ENGL"))
        #expect(reply.english.isEmpty)
    }

    @Test func truncatedSpeechDropsTheHalfSentence() {
        let spoken = TruncatedReply.spoken("你好！今天我们慢", truncated: true)
        #expect(spoken == "你好！")
        #expect(!spoken.contains("慢"))
    }

    private static func truncatedReply(maxTokens: Int) -> String {
        let full = """
        HANZI: 你好！今天我们慢慢说中文。请再说一次，好吗？
        ENGLISH: Hello! Today we will speak Chinese slowly. Please say it again.
        FIX: 我很好
        NOTE: Use 很 before 好, not 是, and keep the sentence short for a beginner.
        """
        var cut = full
        while TokenEstimator.estimate(cut) > maxTokens, !cut.isEmpty {
            cut.removeLast()
        }
        return cut
    }

    private static func endsOnCompleteSegment(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = trimmed.last else { return false }
        if "。！？!?.".contains(last) { return true }
        // A short unpunctuated Chinese phrase is a complete segment if it was not cut mid-tag.
        return !trimmed.contains(" ") && !TruncatedReply.isIncompleteTag(trimmed)
    }
}
