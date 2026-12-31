import Foundation
import Observation

enum LearnerLevel: String, CaseIterable, Sendable {
    case beginner
    case intermediate
    case advanced

    static let `default` = LearnerLevel.beginner
}

@MainActor
@Observable
final class TutorEngine {
    var hanzi = ""
    var pinyin = ""
    var english = ""
    var level: LearnerLevel

    private let llm: any LLMService
    private let attention: any AttentionService

    init(
        llm: any LLMService,
        attention: any AttentionService = MockAttentionService(),
        level: LearnerLevel = .default
    ) {
        self.llm = llm
        self.attention = attention
        self.level = level
        greet()
    }

    func greet() {
        _ = llm
        // Beginner default: short phrase, with pinyin and English always shown.
        hanzi = "你好！"
        pinyin = "Nǐ hǎo!"
        english = "Hi!"
    }

    /// Responds to recognized speech only when the learner is addressing the tutor.
    func handleSpeech(_ utterance: String) {
        guard attention.isAddressingTutor else { return }
        let trimmed = utterance.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        hanzi = trimmed
        pinyin = ""
        english = "Heard you. Asking Teacher Colton…"
    }

    func showAnswer(hanzi: String, pinyin: String, english: String) {
        self.hanzi = hanzi
        self.pinyin = pinyin
        self.english = english
    }
}
