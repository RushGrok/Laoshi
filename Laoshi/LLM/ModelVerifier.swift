import CryptoKit
import Foundation

enum ModelVerifier {
    static func verifyInstalled(
        snapshot: ModelSnapshot,
        storage: ModelStorage
    ) throws {
        for file in snapshot.files {
            let url = storage.fileURL(for: snapshot.model, path: file.path)
            try verifyFile(at: url, expected: file)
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
        if let manifest = storage.readManifest(for: snapshot.model),
           manifest.modelID == snapshot.model.huggingFaceID,
           manifest.files == snapshot.files
        {
            return snapshot.files.allSatisfy { file in
                storage.fileSize(at: storage.fileURL(for: snapshot.model, path: file.path)) == file.size
            }
        }

        do {
            try verifyInstalled(snapshot: snapshot, storage: storage)
            return true
        } catch {
            return false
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
