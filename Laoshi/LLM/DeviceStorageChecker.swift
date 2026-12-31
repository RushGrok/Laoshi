import Foundation

protocol DeviceStorageChecking: Sendable {
    func availableBytes() throws -> Int64
}

struct VolumeStorageChecker: DeviceStorageChecking {
    var directory: URL

    func availableBytes() throws -> Int64 {
        let values = try directory.resourceValues(forKeys: [
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey
        ])
        if let important = values.volumeAvailableCapacityForImportantUsage {
            return important
        }
        if let available = values.volumeAvailableCapacity {
            return Int64(available)
        }
        return 0
    }
}

struct FixedStorageChecker: DeviceStorageChecking {
    var bytes: Int64

    func availableBytes() throws -> Int64 {
        bytes
    }
}
