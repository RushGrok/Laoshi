import Foundation

/// On-disk layout for downloaded MLX weights.
/// Models live in Application Support, not Caches, and are excluded from iCloud backup.
struct ModelStorage: Sendable {
    var rootDirectory: URL

    init(rootDirectory: URL) {
        self.rootDirectory = rootDirectory
    }

    static func applicationSupport() throws -> ModelStorage {
        let fileManager = FileManager.default
        let support = try fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let root = support.appending(path: "Laoshi/Models", directoryHint: .isDirectory)
        let storage = ModelStorage(rootDirectory: root)
        try storage.prepareRoot()
        return storage
    }

    func prepareRoot() throws {
        try FileManager.default.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        try excludeFromBackup(rootDirectory)
    }

    func directory(for model: ModelChoice) -> URL {
        rootDirectory.appending(path: model.storageFolderName, directoryHint: .isDirectory)
    }

    func partialDirectory(for model: ModelChoice) -> URL {
        directory(for: model).appending(path: ".partial", directoryHint: .isDirectory)
    }

    func manifestURL(for model: ModelChoice) -> URL {
        directory(for: model).appending(path: "laoshi-manifest.json")
    }

    func fileURL(for model: ModelChoice, path: String) -> URL {
        directory(for: model).appending(path: path)
    }

    func partialFileURL(for model: ModelChoice, path: String) -> URL {
        partialDirectory(for: model).appending(path: path)
    }

    func prepareModelDirectory(for model: ModelChoice) throws {
        try prepareRoot()
        try FileManager.default.createDirectory(at: directory(for: model), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: partialDirectory(for: model), withIntermediateDirectories: true)
        try excludeFromBackup(directory(for: model))
    }

    func fileSize(at url: URL) -> Int64 {
        // URL resource values can stay cached after a resume overwrite, so read the live file attributes.
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber
        else {
            return 0
        }
        return size.int64Value
    }

    func byteCount(of model: ModelChoice) -> Int64 {
        directorySize(directory(for: model))
    }

    func installedModels() -> [InstalledModelInfo] {
        ModelChoice.allCases.compactMap { model in
            let directory = directory(for: model)
            guard FileManager.default.fileExists(atPath: directory.path) else { return nil }
            let bytes = byteCount(of: model)
            guard bytes > 0 else { return nil }
            return InstalledModelInfo(model: model, byteCount: bytes, directory: directory)
        }
    }

    func totalByteCount() -> Int64 {
        ModelChoice.allCases.reduce(0) { $0 + byteCount(of: $1) }
    }

    func delete(_ model: ModelChoice) throws {
        let directory = directory(for: model)
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
    }

    func deleteAll() throws {
        for model in ModelChoice.allCases {
            try delete(model)
        }
    }

    func deleteModels(except keep: Set<ModelChoice>) throws {
        for model in ModelChoice.allCases where !keep.contains(model) {
            try delete(model)
        }
    }

    func readManifest(for model: ModelChoice) -> ModelInstallManifest? {
        let url = manifestURL(for: model)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(ModelInstallManifest.self, from: data)
    }

    func writeManifest(_ manifest: ModelInstallManifest, for model: ModelChoice) throws {
        let data = try JSONEncoder().encode(manifest)
        try data.write(to: manifestURL(for: model), options: .atomic)
    }

    func promotePartialFile(for model: ModelChoice, path: String) throws {
        let partial = partialFileURL(for: model, path: path)
        let destination = fileURL(for: model, path: path)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: partial, to: destination)
    }

    func removePartialDirectory(for model: ModelChoice) throws {
        let partial = partialDirectory(for: model)
        if FileManager.default.fileExists(atPath: partial.path) {
            try FileManager.default.removeItem(at: partial)
        }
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
    var modelID: String
    var revision: String
    var files: [ModelRemoteFile]
    var verifiedAt: Date
}
