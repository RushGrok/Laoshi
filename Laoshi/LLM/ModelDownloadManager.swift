import Foundation

/// Downloads, verifies, and caches Qwen weights. The runtime never talks to the network.
actor ModelDownloadManager {
    private let storage: ModelStorage
    private let catalog: any ModelCataloging
    private let downloader: any ModelFileDownloading
    private let storageChecker: any DeviceStorageChecking
    private let reachability: any NetworkReachabilityChecking
    private var states: [ModelChoice: ModelInstallState] = [:]
    private var stateHandler: (@Sendable (ModelChoice, ModelInstallState) -> Void)?

    init(
        storage: ModelStorage,
        catalog: any ModelCataloging = HuggingFaceCatalog(),
        downloader: (any ModelFileDownloading)? = nil,
        storageChecker: (any DeviceStorageChecking)? = nil,
        reachability: any NetworkReachabilityChecking = PathNetworkReachability()
    ) {
        self.storage = storage
        self.catalog = catalog
        self.downloader = downloader ?? BackgroundModelDownloader(storage: storage)
        self.storageChecker = storageChecker ?? VolumeStorageChecker(directory: storage.rootDirectory)
        self.reachability = reachability
        for choice in ModelChoice.allCases {
            states[choice] = ModelVerifier.isReadyLocally(choice: choice, storage: storage) ? .ready : .notDownloaded
        }
    }

    static func makeDefault() throws -> ModelDownloadManager {
        ModelDownloadManager(storage: try ModelStorage.applicationSupport())
    }

    func setStateHandler(_ handler: (@Sendable (ModelChoice, ModelInstallState) -> Void)?) {
        stateHandler = handler
    }

    func state(for choice: ModelChoice) -> ModelInstallState {
        if ModelVerifier.isReadyLocally(choice: choice, storage: storage) {
            return .ready
        }
        return states[choice] ?? .notDownloaded
    }

    func isReady(_ choice: ModelChoice) -> Bool {
        ModelVerifier.isReadyLocally(choice: choice, storage: storage)
    }

    func localDirectoryIfReady(_ choice: ModelChoice) -> URL? {
        guard isReady(choice) else { return nil }
        return storage.directory(for: choice)
    }

    func byteCount(of choice: ModelChoice) -> Int64 {
        storage.byteCount(of: choice)
    }

    func prepare(
        _ choice: ModelChoice,
        progress: @escaping @Sendable (ModelDownloadProgress) -> Void
    ) async throws -> URL {
        try storage.prepareModelDirectory(for: choice)

        if isReady(choice) {
            setState(.ready, for: choice)
            let bytes = storage.byteCount(of: choice)
            progress(ModelDownloadProgress(bytesCompleted: bytes, bytesTotal: bytes, bytesPerSecond: 0, estimatedSecondsRemaining: 0))
            return storage.directory(for: choice)
        }

        guard await reachability.isOnline() else {
            setState(.failed, for: choice)
            throw ModelDownloadError.offline
        }

        let snapshot: ModelSnapshot
        do {
            snapshot = try await catalog.snapshot(for: choice)
        } catch {
            setState(.failed, for: choice)
            throw ModelDownloadError.from(error)
        }

        let remaining = remainingBytes(for: snapshot)
        try ensureFreeSpace(needed: remaining)

        setState(.downloading, for: choice)
        let started = Date()
        var completed = completedBytes(for: snapshot)
        let total = snapshot.totalBytes
        progress(Self.makeProgress(completed: completed, total: total, started: started, alreadyHave: completed))

        for file in snapshot.files {
            try Task.checkCancellation()
            let destination = storage.fileURL(for: choice, path: file.path)
            if storage.fileSize(at: destination) == file.size {
                do {
                    try ModelVerifier.verifyFile(at: destination, expected: file)
                    continue
                } catch {
                    try? FileManager.default.removeItem(at: destination)
                }
            }

            let existingPartial = storage.partialFileURL(for: choice, path: file.path)
            if storage.fileSize(at: existingPartial) == file.size {
                do {
                    try ModelVerifier.verifyFile(at: existingPartial, expected: file)
                    try storage.promotePartialFile(for: choice, path: file.path)
                    completed += file.size
                    continue
                } catch {
                    try? FileManager.default.removeItem(at: existingPartial)
                }
            }

            let resumeData = storage.loadResumeData(for: choice, path: file.path)
            let base = completed
            do {
                let result = try await downloader.download(
                    file: file,
                    repositoryID: choice.huggingFaceRepoID,
                    revision: snapshot.revision,
                    resumeData: resumeData
                ) { written in
                    progress(Self.makeProgress(completed: base + written, total: total, started: started, alreadyHave: base))
                }
                storage.clearResumeData(for: choice, path: file.path)
                let partial = storage.partialFileURL(for: choice, path: file.path)
                if result.fileURL.standardizedFileURL != partial.standardizedFileURL {
                    if FileManager.default.fileExists(atPath: partial.path) {
                        try FileManager.default.removeItem(at: partial)
                    }
                    try FileManager.default.createDirectory(at: partial.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try FileManager.default.moveItem(at: result.fileURL, to: partial)
                }
            } catch let resume as DownloadResumeError {
                try? storage.saveResumeData(resume.resumeData, for: choice, path: file.path)
                setState(.failed, for: choice)
                throw ModelDownloadError.connectionLost
            } catch {
                setState(.failed, for: choice)
                throw ModelDownloadError.from(error)
            }

            let partial = storage.partialFileURL(for: choice, path: file.path)
            do {
                try ModelVerifier.verifyFile(at: partial, expected: file)
            } catch {
                try? FileManager.default.removeItem(at: partial)
                setState(.failed, for: choice)
                throw error
            }
            try storage.promotePartialFile(for: choice, path: file.path)
            completed += file.size
        }

        setState(.verifying, for: choice)
        progress(ModelDownloadProgress(bytesCompleted: total, bytesTotal: total, bytesPerSecond: 0, estimatedSecondsRemaining: 0))
        do {
            try ModelVerifier.verifyInstalled(snapshot: snapshot, storage: storage)
        } catch {
            setState(.failed, for: choice)
            throw ModelDownloadError.from(error)
        }

        try storage.writeManifest(
            ModelInstallManifest(
                repoID: choice.huggingFaceRepoID,
                revision: snapshot.revision,
                files: snapshot.files,
                verifiedAt: Date()
            ),
            for: choice
        )
        setState(.ready, for: choice)
        return storage.directory(for: choice)
    }

    func delete(_ choice: ModelChoice) throws {
        try storage.delete(choice)
        setState(.notDownloaded, for: choice)
    }

    private func setState(_ state: ModelInstallState, for choice: ModelChoice) {
        states[choice] = state
        stateHandler?(choice, state)
    }

    private func remainingBytes(for snapshot: ModelSnapshot) -> Int64 {
        snapshot.files.reduce(0) { partial, file in
            let installed = storage.fileSize(at: storage.fileURL(for: snapshot.choice, path: file.path))
            if installed == file.size { return partial }
            return partial + file.size
        }
    }

    private func completedBytes(for snapshot: ModelSnapshot) -> Int64 {
        snapshot.files.reduce(0) { partial, file in
            let installed = storage.fileSize(at: storage.fileURL(for: snapshot.choice, path: file.path))
            return partial + (installed == file.size ? file.size : 0)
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
        completed: Int64,
        total: Int64,
        started: Date,
        alreadyHave: Int64
    ) -> ModelDownloadProgress {
        let elapsed = max(Date().timeIntervalSince(started), 0.001)
        let downloaded = max(completed - alreadyHave, 0)
        let speed = Double(downloaded) / elapsed
        let remaining = max(total - completed, 0)
        let eta: TimeInterval? = speed > 50_000 ? Double(remaining) / speed : nil
        return ModelDownloadProgress(
            bytesCompleted: min(completed, total),
            bytesTotal: total,
            bytesPerSecond: speed,
            estimatedSecondsRemaining: eta
        )
    }
}
