import Testing
@testable import Laoshi

struct SpokenReplyPlannerTests {
    @Test func sentenceChunkerSplitsChineseAndEnglish() {
        #expect(SpeechSentenceChunker.sentences(in: "你好！我是老师。今天慢慢说，好吗？") == [
            "你好！",
            "我是老师。",
            "今天慢慢说，好吗？"
        ])
        #expect(SpeechSentenceChunker.sentences(in: "Hi! Let's speak slowly. OK?") == [
            "Hi!",
            "Let's speak slowly.",
            "OK?"
        ])
    }

    @Test func newlyCompletedSentencesIgnoreTheRemainder() {
        let text = "你好！我是"
        #expect(SpeechSentenceChunker.newlyCompleted(in: text, alreadySpoken: 0) == ["你好！"])
        #expect(SpeechSentenceChunker.split(text).remainder == "我是")
        #expect(SpeechSentenceChunker.newlyCompleted(in: "你好！我是老师。", alreadySpoken: 1) == ["我是老师。"])
    }

    @Test func beginnerChunksSpeakHanziThenEnglish() {
        let chunk = SpeakableChunk(hanzi: "你好！", english: "Hi!", index: 0)
        let segments = SpokenReplyPlanner.segments(for: chunk, level: .beginner)
        #expect(segments == [
            SpokenSegment(language: .chinese, text: "你好！"),
            SpokenSegment(language: .english, text: "Hi!")
        ])
    }

    @Test func intermediateChunksSpeakHanziOnly() {
        let chunk = SpeakableChunk(hanzi: "今天我们慢慢说。", english: "Let's speak slowly today.", index: 1)
        let segments = SpokenReplyPlanner.segments(for: chunk, level: .intermediate)
        #expect(segments == [
            SpokenSegment(language: .chinese, text: "今天我们慢慢说。")
        ])
    }

    @Test func beginnerRateIsSlowerThanAdvanced() {
        #expect(SpokenReplyPlanner.rate(for: .beginner) < SpokenReplyPlanner.rate(for: .advanced))
    }

    @Test func rawTurnResultStillChunksForSpeech() {
        let result = TutorTurnResult(
            learnerText: "你好",
            spokenHanzi: "你好！我是你的中文老师。",
            spokenEnglish: "Hi! I'm your Chinese teacher.",
            pinyin: "Nǐ hǎo!",
            fix: "",
            note: "",
            cancelled: false,
            message: ChatMessage(speaker: .laoshi, hanzi: "你好！我是你的中文老师。")
        )
        let segments = SpokenReplyPlanner.segments(from: result, level: .beginner)
        #expect(segments.map(\.text) == [
            "你好！",
            "Hi!",
            "我是你的中文老师。",
            "I'm your Chinese teacher."
        ])
    }
}
