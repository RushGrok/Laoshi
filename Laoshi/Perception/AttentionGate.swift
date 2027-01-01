import Foundation

/// The app is always listening; there is no mic button.
/// Reply when `AttentionService` says the learner is addressing the tutor,
/// or when the utterance itself names Laoshi / 老师 / 老師.
enum AttentionGate {
    static func shouldRespond(using attention: any AttentionService) -> Bool {
        attention.isAddressingTutor
    }

    static func shouldRespond(state: AttentionState) -> Bool {
        state == .addressing
    }

    /// Wake-word override used by `TutorEngine.handleLearnerUtterance`.
    static func shouldRespond(utterance: String, using attention: any AttentionService) -> Bool {
        if WakePhrase.matches(utterance) {
            return true
        }
        return shouldRespond(using: attention)
    }
}
