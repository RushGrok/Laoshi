import Testing
@testable import Laoshi

struct TutorReplyParserTests {
    @Test func parsesTaggedBeginnerReply() {
        let raw = """
        HANZI: 你好！
        PINYIN: Nǐ hǎo!
        ENGLISH: Hi!
        """
        let reply = TutorReplyParser.parse(raw)

        #expect(!reply.usedFallback)
        #expect(reply.hanzi == "你好！")
        #expect(reply.pinyin == "Nǐ hǎo!")
        #expect(reply.english == "Hi!")
        #expect(reply.captionHanzi == "你好！")
        #expect(reply.captionPinyin == "Nǐ hǎo!")
        #expect(reply.captionEnglish == "Hi!")
    }

    @Test func parsesCorrectionTags() {
        let raw = """
        HANZI: 我们说：我很好。请再说一次。
        PINYIN: Wǒmen shuō: wǒ hěn hǎo. Qǐng zài shuō yí cì.
        ENGLISH: We say: I'm fine. Please say it again.
        FIX: 我很好
        NOTE: Use 很 before 好, not 是.
        """
        let reply = TutorReplyParser.parse(raw)

        #expect(!reply.usedFallback)
        #expect(reply.correction == "我很好")
        #expect(reply.note.contains("很"))
    }

    @Test func parserIsTolerantOfCaseFullwidthColonsAndChineseTags() {
        let raw = """
        hanzi：今天很好。
        拼音：Jīntiān hěn hǎo.
        english: Today is good.
        """
        let reply = TutorReplyParser.parse(raw)

        #expect(!reply.usedFallback)
        #expect(reply.hanzi == "今天很好。")
        #expect(reply.pinyin == "Jīntiān hěn hǎo.")
        #expect(reply.english == "Today is good.")
    }

    @Test func parsesSimpleJSON() {
        let raw = #"{"hanzi":"谢谢","pinyin":"Xièxie","english":"Thank you"}"#
        let reply = TutorReplyParser.parse(raw)

        #expect(!reply.usedFallback)
        #expect(reply.hanzi == "谢谢")
        #expect(reply.pinyin == "Xièxie")
        #expect(reply.english == "Thank you")
    }

    @Test func parsesXMLTags() {
        let raw = "<hanzi>再见</hanzi><pinyin>Zàijiàn</pinyin><english>Goodbye</english>"
        let reply = TutorReplyParser.parse(raw)

        #expect(!reply.usedFallback)
        #expect(reply.hanzi == "再见")
        #expect(reply.pinyin == "Zàijiàn")
        #expect(reply.english == "Goodbye")
    }

    @Test func fallbackKeepsChineseWhenTheModelGoesOffFormat() {
        let raw = "你好！今天我们慢慢说。"
        let reply = TutorReplyParser.parse(raw)

        #expect(reply.usedFallback)
        #expect(reply.hanzi.contains("你好"))
        #expect(reply.captionHanzi == reply.hanzi)
    }

    @Test func fallbackSeparatesPinyinAndEnglishLines() {
        let raw = """
        我听懂了。
        Wǒ tīng dǒng le.
        I understood.
        """
        let reply = TutorReplyParser.parse(raw)

        #expect(reply.usedFallback)
        #expect(reply.hanzi.contains("我听懂了"))
        #expect(reply.pinyin.contains("Wǒ tīng"))
        #expect(reply.english.contains("I understood"))
    }

    @Test func fallbackStripsChatTemplateMarkers() {
        let raw = "<|im_start|>assistant\n慢慢来。<|im_end|>"
        let reply = TutorReplyParser.parse(raw)

        #expect(reply.usedFallback)
        #expect(reply.hanzi == "慢慢来。")
        #expect(!reply.hanzi.contains("<|im_"))
    }

    @Test func emptyModelOutputUsesFallback() {
        let reply = TutorReplyParser.parse("   ")
        #expect(reply.usedFallback)
        #expect(reply.hanzi.isEmpty)
    }

    @Test func mockStructuredReplyRoundTripsThroughTheParser() {
        let raw = MockLLMService.structuredReply(for: "你好", level: .beginner)
        let reply = TutorReplyParser.parse(raw)

        #expect(!reply.usedFallback)
        #expect(reply.hanzi.contains("中文老师"))
        #expect(!reply.english.isEmpty)
        #expect(!raw.contains("PINYIN:"))
    }

    @Test func mockCorrectionReplyAsksTheLearnerToTryAgain() {
        let raw = MockLLMService.structuredReply(for: "我是好", level: .beginner)
        let reply = TutorReplyParser.parse(raw)

        #expect(reply.hanzi.contains("请再说一次"))
        #expect(reply.correction == "我很好")
        #expect(!reply.note.isEmpty)
        #expect(!reply.english.isEmpty)
    }
}
