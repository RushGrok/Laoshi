import Foundation

struct ModelRemoteFile: Sendable, Equatable, Codable {
    var path: String
    var size: Int64
    /// SHA-256 of an LFS object, when Hugging Face provides one.
    var sha256: String?
    /// Git blob SHA-1 for a regular file, when Hugging Face provides one.
    var gitSHA1: String?

    var isLFS: Bool { sha256 != nil }
}

struct ModelSnapshot: Sendable, Equatable {
    var model: ModelChoice
    var revision: String
    var files: [ModelRemoteFile]

    var totalBytes: Int64 {
        files.reduce(0) { $0 + $1.size }
    }
}

struct ModelDownloadProgress: Sendable, Equatable {
    enum Phase: String, Sendable {
        case checkingStorage
        case fetchingFileList
        case downloading
        case verifying
        case finished
    }

    var phase: Phase
    var bytesCompleted: Int64
    var bytesTotal: Int64
    var bytesPerSecond: Double
    var estimatedSecondsRemaining: TimeInterval?

    var fractionCompleted: Double {
        guard bytesTotal > 0 else { return 0 }
        return min(max(Double(bytesCompleted) / Double(bytesTotal), 0), 1)
    }

    var percentText: String {
        "\(Int((fractionCompleted * 100).rounded()))%"
    }

    var megabytesText: String {
        "\(ByteCountFormat.string(from: bytesCompleted)) / \(ByteCountFormat.string(from: bytesTotal))"
    }

    var timeLeftText: String {
        guard let estimatedSecondsRemaining, estimatedSecondsRemaining.isFinite, estimatedSecondsRemaining >= 0 else {
            return "Estimating time left…"
        }
        if estimatedSecondsRemaining < 1 {
            return "Almost done"
        }
        if estimatedSecondsRemaining < 60 {
            return "\(Int(estimatedSecondsRemaining.rounded())) sec left"
        }
        let minutes = Int((estimatedSecondsRemaining / 60).rounded())
        return minutes == 1 ? "1 min left" : "\(minutes) min left"
    }

    var statusText: String {
        switch phase {
        case .checkingStorage:
            "Checking free space…"
        case .fetchingFileList:
            "Looking up the model files…"
        case .downloading:
            "Downloading \(percentText) · \(megabytesText) · \(timeLeftText)"
        case .verifying:
            "Checking the download…"
        case .finished:
            "Download complete"
        }
    }
}

enum ModelDownloadError: Error, LocalizedError, Equatable {
    case offline
    case connectionLost
    case insufficientStorage(needed: Int64, available: Int64)
    case verificationFailed(String)
    case cancelled
    case invalidRepository
    case httpStatus(Int)
    case incompleteFile(String)
    case underlying(String)

    var errorDescription: String? {
        switch self {
        case .offline:
            "No network connection. Connect to Wi-Fi or cellular data, then tap Retry."
        case .connectionLost:
            "The download was interrupted. Your progress was saved. Tap Retry to continue."
        case .insufficientStorage(let needed, let available):
            "Not enough free space. This model needs about \(ByteCountFormat.string(from: needed)), and this device has \(ByteCountFormat.string(from: available)) free. Offload another model or free some space, then tap Retry."
        case .verificationFailed(let detail):
            "The download did not finish cleanly (\(detail)). Tap Retry to download the missing pieces."
        case .cancelled:
            "Download cancelled."
        case .invalidRepository:
            "The model repository ID is invalid."
        case .httpStatus(let code):
            "Hugging Face returned HTTP \(code). Tap Retry in a moment."
        case .incompleteFile(let path):
            "\(path) is incomplete. Tap Retry to resume the download."
        case .underlying(let message):
            message
        }
    }

    static func from(_ error: Error) -> ModelDownloadError {
        if let downloadError = error as? ModelDownloadError {
            return downloadError
        }
        if error is CancellationError {
            return .cancelled
        }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain {
            switch nsError.code {
            case NSURLErrorNotConnectedToInternet, NSURLErrorDataNotAllowed:
                return .offline
            case NSURLErrorNetworkConnectionLost, NSURLErrorTimedOut, NSURLErrorCannotConnectToHost, NSURLErrorInternationalRoamingOff:
                return .connectionLost
            case NSURLErrorCancelled:
                return .cancelled
            default:
                return .underlying(error.localizedDescription)
            }
        }
        if nsError.domain == NSPOSIXErrorDomain && nsError.code == ENOSPC {
            return .insufficientStorage(needed: 0, available: 0)
        }
        return .underlying(error.localizedDescription)
    }
}

struct InstalledModelInfo: Sendable, Equatable, Identifiable {
    var model: ModelChoice
    var byteCount: Int64
    var directory: URL

    var id: String { model.rawValue }
}

enum ModelStoragePolicy {
    /// Extra free space kept after the download so iOS is not left with a full disk.
    static let headroomBytes: Int64 = 150 * 1024 * 1024

    static func requiredFreeBytes(forDownloadBytes downloadBytes: Int64) -> Int64 {
        downloadBytes + headroomBytes
    }
}
