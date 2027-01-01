import Foundation
import Network

protocol NetworkReachabilityChecking: Sendable {
    func isOnline() async -> Bool
}

struct PathNetworkReachability: NetworkReachabilityChecking {
    func isOnline() async -> Bool {
        await withCheckedContinuation { continuation in
            let monitor = NWPathMonitor()
            let queue = DispatchQueue(label: "laoshi.network-reachability")
            let resumed = ResumeOnce()
            monitor.pathUpdateHandler = { path in
                guard resumed.take() else { return }
                monitor.cancel()
                continuation.resume(returning: path.status == .satisfied)
            }
            monitor.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 2) {
                guard resumed.take() else { return }
                monitor.cancel()
                // If the path never arrives, let the download attempt decide.
                continuation.resume(returning: true)
            }
        }
    }
}

struct AlwaysOnlineReachability: NetworkReachabilityChecking {
    func isOnline() async -> Bool { true }
}

struct AlwaysOfflineReachability: NetworkReachabilityChecking {
    func isOnline() async -> Bool { false }
}

private final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var available = true

    func take() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard available else { return false }
        available = false
        return true
    }
}
