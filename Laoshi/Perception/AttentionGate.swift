import Foundation

/// The app is always listening; there is no mic button. Later sprints add gaze,
/// speaker identity, and the learner saying 老師 / Laoshi. This stub only
/// forwards `AttentionService.isAddressingTutor`.
enum AttentionGate {
    static func shouldRespond(using attention: any AttentionService) -> Bool {
        attention.isAddressingTutor
    }

    static func shouldRespond(state: AttentionState) -> Bool {
        state == .addressing
    }
}
