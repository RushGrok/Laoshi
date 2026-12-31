import Foundation
import Synchronization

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
final class MockAttentionService: AttentionService, Sendable {
    private let stateBox: Mutex<AttentionState>

    init(state: AttentionState = .addressing) {
        stateBox = Mutex(state)
    }

    var state: AttentionState {
        get { stateBox.withLock { $0 } }
        set { stateBox.withLock { $0 = newValue } }
    }

    var isAddressingTutor: Bool {
        state == .addressing
    }
}
