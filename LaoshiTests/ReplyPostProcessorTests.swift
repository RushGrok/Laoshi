import Testing
@testable import Laoshi

struct ReplyPostProcessorTests {
    @Test func generatesToneMarkedPinyinForCommonWords() {
        #expect(PinyinGenerator.pinyin(for: "你好").localizedCaseInsensitiveContains("nǐ hǎo"))
        #expect(PinyinGenerator.pinyin(for: "谢谢").localizedCaseInsensitiveContains("xiè xiè"))
        #expect(PinyinGenerator.pinyin(for: "我很好").localizedCaseInsensitiveContains("wǒ hěn hǎo"))
    }

    @Test func generatedPinyinKeepsToneMarksNotToneNumbers() {
        let pinyin = PinyinGenerator.pinyin(for: "你好")
        #expect(pinyin.contains("ǐ") || pinyin.contains("Ǐ"))
        #expect(pinyin.contains("ǎ") || pinyin.contains("Ǎ"))
        #expect(!pinyin.contains("3"))
    }

    @Test func generatedPinyinWinsOverModelPinyin() {
        let parsed = TutorReplyParser.parse(
            """
            HANZI: 你好
            PINYIN: ni3 hao3
            ENGLISH: Hi
            """
        )
        #expect(parsed.pinyin == "ni3 hao3")

        let caption = TutorReplyPostProcessor.caption(from: parsed)
        #expect(caption.hanzi == "你好")
        #expect(caption.english == "Hi")
        #expect(caption.pinyin.localizedCaseInsensitiveContains("nǐ hǎo"))
        #expect(caption.pinyin != "ni3 hao3")
        #expect(!caption.pinyin.contains("ni3"))
    }

    @Test func parserStillAcceptsAPinyinLine() {
        let reply = TutorReplyParser.parse(
            """
            HANZI: 谢谢
            PINYIN: xie xie
            ENGLISH: Thank you
            """
        )
        #expect(!reply.usedFallback)
        #expect(reply.pinyin == "xie xie")
        #expect(reply.hanzi == "谢谢")
    }

    @Test func convertsSimplifiedToTraditional() {
        #expect(ScriptConverter.convert("老师", to: .traditional) == "老師")
        #expect(ScriptConverter.convert("汉字", to: .traditional) == "漢字")
    }

    @Test func convertsTraditionalToSimplified() {
        #expect(ScriptConverter.convert("老師", to: .simplified) == "老师")
        #expect(ScriptConverter.convert("漢字", to: .simplified) == "汉字")
    }

    @Test func postProcessorAppliesPreferredScriptThenPinyin() {
        let reply = TutorReply(
            hanzi: "老师好",
            pinyin: "wrong",
            english: "Hello, teacher"
        )

        let simplified = TutorReplyPostProcessor.caption(from: reply, script: .simplified)
        #expect(simplified.hanzi == "老师好")
        #expect(simplified.pinyin.localizedCaseInsensitiveContains("lǎo shī"))
        #expect(simplified.english == "Hello, teacher")

        let traditional = TutorReplyPostProcessor.caption(from: reply, script: .traditional)
        #expect(traditional.hanzi == "老師好")
        #expect(traditional.pinyin.localizedCaseInsensitiveContains("lǎo shī"))
    }

    @Test func parseThenPostProcessProducesChatMessageFields() {
        let caption = TutorReplyPostProcessor.caption(
            parsing: """
            HANZI: 我很好
            PINYIN: wo hen hao
            ENGLISH: I'm fine
            """,
            script: .simplified
        )
        #expect(caption.hanzi == "我很好")
        #expect(caption.pinyin.localizedCaseInsensitiveContains("wǒ hěn hǎo"))
        #expect(caption.english == "I'm fine")
    }

    @Test func overrideTableIsEmptyUntilToneSprint() {
        #expect(PinyinOverrideTable.entries.isEmpty)
    }
}
