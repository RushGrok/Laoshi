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
            let resumed = MutexFlag()
            monitor.pathUpdateHandler = { path in
                guard resumed.take() else { return }
                monitor.cancel()
                continuation.resume(returning: path.status == .satisfied)
            }
            monitor.start(queue: queue)
        }
    }
}

struct AlwaysOnlineReachability: NetworkReachabilityChecking {
    func isOnline() async -> Bool { true }
}

struct AlwaysOfflineReachability: NetworkReachabilityChecking {
    func isOnline() async -> Bool { false }
}

/// Tiny lock so the path monitor resumes the continuation once.
private final class MutexFlag: @unchecked Sendable {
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
