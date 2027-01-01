import Foundation

/// Fan-out for microphone frames. Recognition and a later PitchTracker
/// subscribe here so the app never opens a second mic session.
final class AudioFrameHub: @unchecked Sendable {
    private let lock = NSLock()
    private var subscribers: [UUID: AsyncStream<AudioFrame>.Continuation] = [:]

    func subscribe() -> AsyncStream<AudioFrame> {
        AsyncStream { continuation in
            let id = UUID()
            lock.lock()
            subscribers[id] = continuation
            lock.unlock()
            continuation.onTermination = { [weak self] _ in
                self?.remove(id)
            }
        }
    }

    func broadcast(_ frame: AudioFrame) {
        lock.lock()
        let continuations = Array(subscribers.values)
        lock.unlock()
        for continuation in continuations {
            continuation.yield(frame)
        }
    }

    func finishAll() {
        lock.lock()
        let continuations = Array(subscribers.values)
        subscribers.removeAll()
        lock.unlock()
        for continuation in continuations {
            continuation.finish()
        }
    }

    private func remove(_ id: UUID) {
        lock.lock()
        subscribers[id] = nil
        lock.unlock()
    }
}
