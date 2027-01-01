import Foundation

enum RecognitionEvent: Sendable, Equatable {
    /// In-progress hypothesis. Replaces the previous partial.
    case partial(String)
    /// Recognizer committed this span of speech.
    case finalized(String)
    /// Recognition restarted to keep a long session going. Keep committed text.
    case restarted
    case failed(String)
}

protocol RecognitionStreaming: AnyObject, Sendable {
    func events() -> AsyncStream<RecognitionEvent>
    func start() async throws
    func stop()
}
