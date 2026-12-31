import Foundation

/// Downloads, verifies, caches, and offloads MLX models.
/// Later sprints should ask this type for a local directory instead of talking to Hugging Face.
actor ModelDownloadManager {
    private let storage: ModelStorage
    private let catalog: any ModelCataloging
    private let downloader: any ModelFileDownloading
    private let storageChecker: any DeviceStorageChecking
    private let reachability: any NetworkReachabilityChecking
    private var keepOtherModels: Bool

    init(
        storage: ModelStorage,
        catalog: any ModelCataloging = HuggingFaceCatalog(),
        downloader: any ModelFileDownloading = ResumableFileDownloader(),
        storageChecker: (any DeviceStorageChecking)? = nil,
        reachability: any NetworkReachabilityChecking = PathNetworkReachability(),
        keepOtherModels: Bool = false
    ) {
        self.storage = storage
        self.catalog = catalog
        self.downloader = downloader
        self.storageChecker = storageChecker ?? VolumeStorageChecker(directory: storage.rootDirectory)
        self.reachability = reachability
        self.keepOtherModels = keepOtherModels
    }

    static func makeDefault(keepOtherModels: Bool = false) throws -> ModelDownloadManager {
        let storage = try ModelStorage.applicationSupport()
        return ModelDownloadManager(storage: storage, keepOtherModels: keepOtherModels)
    }

    func setKeepOtherModels(_ keep: Bool) {
        keepOtherModels = keep
    }

    func installedModels() -> [InstalledModelInfo] {
        storage.installedModels()
    }

    func byteCount(of model: ModelChoice) -> Int64 {
        storage.byteCount(of: model)
    }

    func totalByteCount() -> Int64 {
        storage.totalByteCount()
    }

    func localDirectory(for model: ModelChoice) -> URL {
        storage.directory(for: model)
    }

    /// True when a previous verified download is still on disk.
    func isInstalled(_ model: ModelChoice) -> Bool {
        guard let manifest = storage.readManifest(for: model) else { return false }
        let snapshot = ModelSnapshot(
            model: model,
            revision: manifest.revision,
            files: manifest.files
        )
        return ModelVerifier.isInstalled(snapshot: snapshot, storage: storage)
    }

    /// Returns a verified local directory, downloading or resuming if needed.
    func prepare(
        _ model: ModelChoice,
        progress: @escaping @Sendable (ModelDownloadProgress) -> Void
    ) async throws -> URL {
        try storage.prepareModelDirectory(for: model)

        if isInstalled(model) {
            try applyRetention(keeping: model)
            progress(
                ModelDownloadProgress(
                    phase: .finished,
                    bytesCompleted: storage.byteCount(of: model),
                    bytesTotal: storage.byteCount(of: model),
                    bytesPerSecond: 0,
                    estimatedSecondsRemaining: 0
                )
            )
            return storage.directory(for: model)
        }

        progress(
            ModelDownloadProgress(
                phase: .checkingStorage,
                bytesCompleted: 0,
                bytesTotal: model.approximateByteCount,
                bytesPerSecond: 0,
                estimatedSecondsRemaining: nil
            )
        )

        guard await reachability.isOnline() else {
            throw ModelDownloadError.offline
        }

        progress(
            ModelDownloadProgress(
                phase: .fetchingFileList,
                bytesCompleted: 0,
                bytesTotal: model.approximateByteCount,
                bytesPerSecond: 0,
                estimatedSecondsRemaining: nil
            )
        )

        let snapshot: ModelSnapshot
        do {
            snapshot = try await catalog.snapshot(for: model)
        } catch {
            throw ModelDownloadError.from(error)
        }

        let remaining = remainingBytes(for: snapshot)
        try ensureFreeSpace(needed: remaining)

        let started = Date()
        var completedBeforeCurrent = completedBytes(for: snapshot)
        let total = snapshot.totalBytes

        for file in snapshot.files {
            try Task.checkCancellation()

            let destination = storage.fileURL(for: model, path: file.path)
            if storage.fileSize(at: destination) == file.size {
                do {
                    try ModelVerifier.verifyFile(at: destination, expected: file)
                    continue
                } catch {
                    try? FileManager.default.removeItem(at: destination)
                }
            }

            let partial = storage.partialFileURL(for: model, path: file.path)
            var resumeFrom = storage.fileSize(at: partial)
            if resumeFrom > file.size {
                try? FileManager.default.removeItem(at: partial)
                resumeFrom = 0
            }
            if resumeFrom == file.size {
                do {
                    try ModelVerifier.verifyFile(at: partial, expected: file)
                    try storage.promotePartialFile(for: model, path: file.path)
                    completedBeforeCurrent += file.size
                    continue
                } catch {
                    try? FileManager.default.removeItem(at: partial)
                    resumeFrom = 0
                }
            }

            let alreadyHave = completedBeforeCurrent + resumeFrom
            let completedBase = completedBeforeCurrent
            do {
                try await downloader.download(
                    file: file,
                    repositoryID: model.huggingFaceID,
                    revision: snapshot.revision,
                    to: partial,
                    resumeFrom: resumeFrom
                ) { written in
                    let completed = completedBase + written
                    progress(
                        Self.makeProgress(
                            phase: .downloading,
                            completed: completed,
                            total: total,
                            started: started,
                            alreadyHaveAtStart: alreadyHave
                        )
                    )
                }
            } catch {
                throw ModelDownloadError.from(error)
            }

            do {
                try ModelVerifier.verifyFile(at: partial, expected: file)
            } catch {
                try? FileManager.default.removeItem(at: partial)
                throw error
            }

            try storage.promotePartialFile(for: model, path: file.path)
            completedBeforeCurrent += file.size
        }

        progress(
            ModelDownloadProgress(
                phase: .verifying,
                bytesCompleted: total,
                bytesTotal: total,
                bytesPerSecond: 0,
                estimatedSecondsRemaining: 0
            )
        )

        do {
            try ModelVerifier.verifyInstalled(snapshot: snapshot, storage: storage)
        } catch {
            throw ModelDownloadError.from(error)
        }

        try storage.writeManifest(
            ModelInstallManifest(
                modelID: model.huggingFaceID,
                revision: snapshot.revision,
                files: snapshot.files,
                verifiedAt: Date()
            ),
            for: model
        )
        try storage.removePartialDirectory(for: model)
        try applyRetention(keeping: model)

        progress(
            ModelDownloadProgress(
                phase: .finished,
                bytesCompleted: total,
                bytesTotal: total,
                bytesPerSecond: 0,
                estimatedSecondsRemaining: 0
            )
        )
        return storage.directory(for: model)
    }

    func offload(_ model: ModelChoice) throws {
        try storage.delete(model)
    }

    func offloadAll() throws {
        try storage.deleteAll()
    }

    private func applyRetention(keeping model: ModelChoice) throws {
        if keepOtherModels {
            return
        }
        try storage.deleteModels(except: [model])
    }

    private func remainingBytes(for snapshot: ModelSnapshot) -> Int64 {
        snapshot.files.reduce(0) { partial, file in
            let installed = storage.fileSize(at: storage.fileURL(for: snapshot.model, path: file.path))
            if installed == file.size {
                return partial
            }
            let partialSize = storage.fileSize(at: storage.partialFileURL(for: snapshot.model, path: file.path))
            let have = min(max(partialSize, 0), file.size)
            return partial + (file.size - have)
        }
    }

    private func completedBytes(for snapshot: ModelSnapshot) -> Int64 {
        snapshot.files.reduce(0) { partial, file in
            let installed = storage.fileSize(at: storage.fileURL(for: snapshot.model, path: file.path))
            if installed == file.size {
                return partial + file.size
            }
            let partialSize = min(storage.fileSize(at: storage.partialFileURL(for: snapshot.model, path: file.path)), file.size)
            return partial + partialSize
        }
    }

    private func ensureFreeSpace(needed: Int64) throws {
        let available = try storageChecker.availableBytes()
        let required = ModelStoragePolicy.requiredFreeBytes(forDownloadBytes: needed)
        if available < required {
            throw ModelDownloadError.insufficientStorage(needed: required, available: available)
        }
    }

    private static func makeProgress(
        phase: ModelDownloadProgress.Phase,
        completed: Int64,
        total: Int64,
        started: Date,
        alreadyHaveAtStart: Int64
    ) -> ModelDownloadProgress {
        let elapsed = max(Date().timeIntervalSince(started), 0.001)
        let downloadedThisSession = max(completed - alreadyHaveAtStart, 0)
        let speed = Double(downloadedThisSession) / elapsed
        let remaining = max(total - completed, 0)
        let eta: TimeInterval?
        if speed > 50_000 {
            eta = Double(remaining) / speed
        } else {
            eta = nil
        }
        return ModelDownloadProgress(
            phase: phase,
            bytesCompleted: min(completed, total),
            bytesTotal: total,
            bytesPerSecond: speed,
            estimatedSecondsRemaining: eta
        )
    }
}
