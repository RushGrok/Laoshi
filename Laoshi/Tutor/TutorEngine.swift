import Foundation
import Observation

@MainActor
@Observable
final class TutorEngine {
    var hanzi = ""
    var pinyin = ""
    var english = ""

    private let llm: any LLMService

    init(llm: any LLMService) {
        self.llm = llm
        greet()
    }

    func greet() {
        _ = llm
        hanzi = "你好！我是 Colton 老師。"
        pinyin = "Nǐ hǎo! Wǒ shì Colton lǎoshī."
        english = "Hi! I'm Teacher Colton."
    }
}
