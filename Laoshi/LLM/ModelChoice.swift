import Foundation

enum ModelChoice: String, CaseIterable, Sendable, Codable, Identifiable {
    case qwen0_5B
    case qwen1_5B
    case qwen3B

    /// Sprint 3 default: the 1.5B 4-bit model.
    static let `default` = ModelChoice.qwen1_5B

    /// Tiny model used by Sprint 2 timing checks and unit tests.
    static let runtimeTest = ModelChoice.qwen0_5B

    var id: String { rawValue }

    var huggingFaceID: String {
        switch self {
        case .qwen0_5B:
            "mlx-community/Qwen2.5-0.5B-Instruct-4bit"
        case .qwen1_5B:
            "mlx-community/Qwen2.5-1.5B-Instruct-4bit"
        case .qwen3B:
            "mlx-community/Qwen2.5-3B-Instruct-4bit"
        }
    }

    var displayName: String {
        switch self {
        case .qwen0_5B:
            "Qwen2.5 0.5B Instruct (4-bit)"
        case .qwen1_5B:
            "Qwen2.5 1.5B Instruct (4-bit)"
        case .qwen3B:
            "Qwen2.5 3B Instruct (4-bit)"
        }
    }

    var shortName: String {
        switch self {
        case .qwen0_5B:
            "0.5B"
        case .qwen1_5B:
            "1.5B"
        case .qwen3B:
            "3B"
        }
    }

    /// Fallback size used before the Hugging Face file list is fetched.
    var approximateByteCount: Int64 {
        switch self {
        case .qwen0_5B:
            290_000_000
        case .qwen1_5B:
            882_000_000
        case .qwen3B:
            1_750_000_000
        }
    }

    var sizeDescription: String {
        ByteCountFormat.string(from: approximateByteCount)
    }

    var memoryNote: String? {
        switch self {
        case .qwen0_5B:
            "Smallest and fastest. Good for a first download or a 4 GB iPad mini."
        case .qwen1_5B:
            "Default. Better answers, still comfortable on iPhone 17."
        case .qwen3B:
            "Largest. Needs more memory; prefer iPhone 17 over a 4 GB iPad mini."
        }
    }

    /// Directory name under Application Support.
    var storageFolderName: String {
        huggingFaceID.replacingOccurrences(of: "/", with: "--")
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
