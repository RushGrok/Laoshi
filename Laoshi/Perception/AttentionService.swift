import Foundation

enum AttentionState: String, Sendable {
    case addressing
    case sideConversation
    case away
}

/// Tells the tutor whether the learner is talking to it.
/// Planned signals:
/// - camera gaze / face toward the screen (Vision)
/// - speaker is the learner (voice)
/// - language and turn-taking cues
/// - saying "Laoshi" / "老師" to explicitly address it
protocol AttentionService: AnyObject, Sendable {
    var state: AttentionState { get }
    var isAddressingTutor: Bool { get }
}

/// Placeholder that always treats the learner as addressing the tutor.
final class MockAttentionService: AttentionService, @unchecked Sendable {
    var state: AttentionState

    init(state: AttentionState = .addressing) {
        self.state = state
    }

    var isAddressingTutor: Bool {
        state == .addressing
    }
}
