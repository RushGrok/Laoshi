import Foundation

/// On-disk layout: Application Support/LaoshiModels/<hf-repo-name>/
struct ModelStorage: Sendable {
    var rootDirectory: URL

    init(rootDirectory: URL) {
        self.rootDirectory = rootDirectory
    }

    static func applicationSupport() throws -> ModelStorage {
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let root = support.appending(path: "LaoshiModels", directoryHint: .isDirectory)
        let storage = ModelStorage(rootDirectory: root)
        try storage.prepareRoot()
        return storage
    }

    func prepareRoot() throws {
        try FileManager.default.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        try excludeFromBackup(rootDirectory)
    }

    func directory(for choice: ModelChoice) -> URL {
        rootDirectory.appending(path: choice.storageFolderName, directoryHint: .isDirectory)
    }

    func partialDirectory(for choice: ModelChoice) -> URL {
        directory(for: choice).appending(path: ".partial", directoryHint: .isDirectory)
    }

    func resumeDirectory(for choice: ModelChoice) -> URL {
        directory(for: choice).appending(path: ".resume", directoryHint: .isDirectory)
    }

    func manifestURL(for choice: ModelChoice) -> URL {
        directory(for: choice).appending(path: "laoshi-manifest.json")
    }

    func fileURL(for choice: ModelChoice, path: String) -> URL {
        directory(for: choice).appending(path: path)
    }

    func partialFileURL(for choice: ModelChoice, path: String) -> URL {
        partialDirectory(for: choice).appending(path: path)
    }

    func resumeDataURL(for choice: ModelChoice, path: String) -> URL {
        let safe = path.replacingOccurrences(of: "/", with: "_")
        return resumeDirectory(for: choice).appending(path: "\(safe).resume")
    }

    func prepareModelDirectory(for choice: ModelChoice) throws {
        try prepareRoot()
        try FileManager.default.createDirectory(at: directory(for: choice), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: partialDirectory(for: choice), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: resumeDirectory(for: choice), withIntermediateDirectories: true)
        try excludeFromBackup(directory(for: choice))
    }

    func fileSize(at url: URL) -> Int64 {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber
        else {
            return 0
        }
        return size.int64Value
    }

    func byteCount(of choice: ModelChoice) -> Int64 {
        directorySize(directory(for: choice))
    }

    func delete(_ choice: ModelChoice) throws {
        let directory = directory(for: choice)
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
    }

    func readManifest(for choice: ModelChoice) -> ModelInstallManifest? {
        guard let data = try? Data(contentsOf: manifestURL(for: choice)) else { return nil }
        return try? JSONDecoder().decode(ModelInstallManifest.self, from: data)
    }

    func writeManifest(_ manifest: ModelInstallManifest, for choice: ModelChoice) throws {
        let data = try JSONEncoder().encode(manifest)
        try data.write(to: manifestURL(for: choice), options: .atomic)
    }

    func saveResumeData(_ data: Data, for choice: ModelChoice, path: String) throws {
        try FileManager.default.createDirectory(at: resumeDirectory(for: choice), withIntermediateDirectories: true)
        try data.write(to: resumeDataURL(for: choice, path: path), options: .atomic)
    }

    func loadResumeData(for choice: ModelChoice, path: String) -> Data? {
        try? Data(contentsOf: resumeDataURL(for: choice, path: path))
    }

    func clearResumeData(for choice: ModelChoice, path: String) {
        try? FileManager.default.removeItem(at: resumeDataURL(for: choice, path: path))
    }

    func promotePartialFile(for choice: ModelChoice, path: String) throws {
        let partial = partialFileURL(for: choice, path: path)
        let destination = fileURL(for: choice, path: path)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: partial, to: destination)
    }

    private func excludeFromBackup(_ url: URL) throws {
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var mutable = url
        try mutable.setResourceValues(values)
    }

    private func directorySize(_ url: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            total += fileSize(at: fileURL)
        }
        return total
    }
}

struct ModelInstallManifest: Sendable, Equatable, Codable {
    var repoID: String
    var revision: String
    var files: [ModelRemoteFile]
    var verifiedAt: Date
}
