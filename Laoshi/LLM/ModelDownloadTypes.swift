import Foundation

enum ModelInstallState: String, Sendable, Equatable {
    case notDownloaded
    case downloading
    case verifying
    case ready
    case failed
}

struct ModelRemoteFile: Sendable, Equatable, Codable {
    var path: String
    var size: Int64
    var sha256: String?
    var gitSHA1: String?
}

struct ModelSnapshot: Sendable, Equatable {
    var choice: ModelChoice
    var revision: String
    var files: [ModelRemoteFile]

    var totalBytes: Int64 {
        files.reduce(0) { $0 + $1.size }
    }
}

struct ModelDownloadProgress: Sendable, Equatable {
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

    var sizeText: String {
        "\(ByteCountFormat.string(from: bytesCompleted)) / \(ByteCountFormat.string(from: bytesTotal))"
    }

    var timeLeftText: String {
        guard let estimatedSecondsRemaining, estimatedSecondsRemaining.isFinite, estimatedSecondsRemaining >= 0 else {
            return "Estimating time left…"
        }
        if estimatedSecondsRemaining < 1 { return "Almost done" }
        if estimatedSecondsRemaining < 60 {
            return "\(Int(estimatedSecondsRemaining.rounded())) sec left"
        }
        let minutes = Int((estimatedSecondsRemaining / 60).rounded())
        return minutes == 1 ? "1 min left" : "\(minutes) min left"
    }
}

enum ModelDownloadError: Error, LocalizedError, Equatable {
    case offline
    case connectionLost
    case insufficientStorage(needed: Int64, available: Int64)
    case verificationFailed(String)
    case cancelled
    case httpStatus(Int)
    case incompleteFile(String)
    case underlying(String)

    var errorDescription: String? {
        switch self {
        case .offline:
            "No network connection. Connect to Wi-Fi or cellular data, then tap Retry."
        case .connectionLost:
            "The download was interrupted. Progress was saved. Tap Retry to continue."
        case .insufficientStorage(let needed, let available):
            "Not enough free space. This download needs the model size plus a safety margin of at least 300 MB or 20%, whichever is larger (about \(ByteCountFormat.string(from: needed)) total). This device has \(ByteCountFormat.string(from: available)) free."
        case .verificationFailed(let detail):
            "The download did not finish cleanly (\(detail)). Tap Retry."
        case .cancelled:
            "Download cancelled."
        case .httpStatus(let code):
            "Hugging Face returned HTTP \(code). Tap Retry in a moment."
        case .incompleteFile(let path):
            "\(path) is incomplete. Tap Retry to resume."
        case .underlying(let message):
            message
        }
    }

    static func from(_ error: Error) -> ModelDownloadError {
        if let downloadError = error as? ModelDownloadError { return downloadError }
        if error is CancellationError { return .cancelled }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain {
            switch nsError.code {
            case NSURLErrorNotConnectedToInternet, NSURLErrorDataNotAllowed:
                return .offline
            case NSURLErrorNetworkConnectionLost, NSURLErrorTimedOut, NSURLErrorCannotConnectToHost:
                return .connectionLost
            case NSURLErrorCancelled:
                return .cancelled
            default:
                return .underlying(error.localizedDescription)
            }
        }
        return .underlying(error.localizedDescription)
    }
}

enum ByteCountFormat {
    static func string(from bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useMB, .useGB]
        formatter.countStyle = .file
        formatter.includesUnit = true
        formatter.isAdaptive = true
        return formatter.string(fromByteCount: bytes)
    }
}

enum ModelStoragePolicy {
    static let minimumMarginBytes: Int64 = 300 * 1024 * 1024

    static func safetyMarginBytes(forDownloadBytes downloadBytes: Int64) -> Int64 {
        max(downloadBytes / 5, minimumMarginBytes)
    }

    static func requiredFreeBytes(forDownloadBytes downloadBytes: Int64) -> Int64 {
        downloadBytes + safetyMarginBytes(forDownloadBytes: downloadBytes)
    }
}

extension ModelChoice {
    var displayName: String {
        switch self {
        case .qwen0_5B: "Qwen2.5 0.5B Instruct (4-bit)"
        case .qwen1_5B: "Qwen2.5 1.5B Instruct (4-bit)"
        }
    }

    var shortName: String {
        switch self {
        case .qwen0_5B: "0.5B"
        case .qwen1_5B: "1.5B"
        }
    }

    /// Folder name under Application Support/LaoshiModels.
    var storageFolderName: String {
        huggingFaceRepoID.split(separator: "/").last.map(String.init) ?? huggingFaceRepoID
    }

    /// Pinned mlx-community commit, looked up from the Hugging Face API.
    var huggingFaceRevision: String {
        switch self {
        case .qwen0_5B:
            "a5339a4131f135d0fdc6a5c8b5bbed2753bbe0f3"
        case .qwen1_5B:
            "8b403126fc14f14cfc99bb4cfa72ecbc129ea677"
        }
    }

    var approximateByteCount: Int64 {
        switch self {
        case .qwen0_5B: 290_000_000
        case .qwen1_5B: 882_000_000
        }
    }

    var sizeDescription: String {
        ByteCountFormat.string(from: approximateByteCount)
    }
}

enum DeviceMemory {
    /// 2021 iPad mini and other 4 GB devices report a little under 4 GiB.
    static var isFourGigabyteClass: Bool {
        ProcessInfo.processInfo.physicalMemory < 5_000_000_000
    }

    static var recommendedChoice: ModelChoice {
        isFourGigabyteClass ? .qwen0_5B : .default
    }
}
