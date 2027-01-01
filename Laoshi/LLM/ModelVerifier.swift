import CryptoKit
import Foundation

enum ModelVerifier {
    static func verifyInstalled(snapshot: ModelSnapshot, storage: ModelStorage) throws {
        for file in snapshot.files {
            try verifyFile(at: storage.fileURL(for: snapshot.choice, path: file.path), expected: file)
        }
        let directory = storage.directory(for: snapshot.choice)
        let config = directory.appending(path: "config.json")
        guard storage.fileSize(at: config) > 0 else {
            throw ModelDownloadError.verificationFailed("config.json is missing.")
        }
        let weights = snapshot.files.contains { $0.path.hasSuffix(".safetensors") }
        guard weights else {
            throw ModelDownloadError.verificationFailed("No safetensors weights were listed.")
        }
    }

    static func verifyFile(at url: URL, expected: ModelRemoteFile) throws {
        let size = fileSize(at: url)
        guard size == expected.size else {
            throw ModelDownloadError.incompleteFile(expected.path)
        }
        if let sha256 = expected.sha256 {
            let digest = try sha256Hex(of: url)
            guard digest == sha256.lowercased() else {
                throw ModelDownloadError.verificationFailed("\(expected.path) checksum did not match.")
            }
        } else if let gitSHA1 = expected.gitSHA1 {
            let digest = try gitBlobSHA1(of: url, size: expected.size)
            guard digest == gitSHA1.lowercased() else {
                throw ModelDownloadError.verificationFailed("\(expected.path) checksum did not match.")
            }
        }
    }

    static func isInstalled(snapshot: ModelSnapshot, storage: ModelStorage) -> Bool {
        if let manifest = storage.readManifest(for: snapshot.choice),
           manifest.repoID == snapshot.choice.huggingFaceRepoID,
           manifest.files == snapshot.files
        {
            return snapshot.files.allSatisfy { file in
                storage.fileSize(at: storage.fileURL(for: snapshot.choice, path: file.path)) == file.size
            }
        }
        do {
            try verifyInstalled(snapshot: snapshot, storage: storage)
            return true
        } catch {
            return false
        }
    }

    /// Local-only readiness: a verified manifest and matching file sizes. No network.
    static func isReadyLocally(choice: ModelChoice, storage: ModelStorage) -> Bool {
        guard let manifest = storage.readManifest(for: choice),
              manifest.repoID == choice.huggingFaceRepoID,
              manifest.files.contains(where: { $0.path == "config.json" }),
              manifest.files.contains(where: { $0.path.hasSuffix(".safetensors") })
        else {
            return false
        }
        return manifest.files.allSatisfy { file in
            storage.fileSize(at: storage.fileURL(for: choice, path: file.path)) == file.size
        }
    }

    static func sha256Hex(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 1024 * 1024) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func gitBlobSHA1(of url: URL, size: Int64) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = Insecure.SHA1()
        hasher.update(data: Data("blob \(size)\0".utf8))
        while true {
            let chunk = try handle.read(upToCount: 1024 * 1024) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func fileSize(at url: URL) -> Int64 {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber
        else {
            return -1
        }
        return size.int64Value
    }
}
