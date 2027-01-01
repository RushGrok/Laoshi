import CryptoKit
import Foundation
import Testing
@testable import Laoshi

@Suite(.serialized)
struct ModelDownloadManagerTests {
    @Test func stateMovesFromNotDownloadedThroughReady() async throws {
        let fixture = try DownloadFixture.make()
        defer { fixture.cleanup() }

        #expect(await fixture.manager.state(for: .qwen0_5B) == .notDownloaded)

        let states = StateLog()
        await fixture.manager.setStateHandler { choice, state in
            guard choice == .qwen0_5B else { return }
            states.append(state)
        }

        _ = try await fixture.manager.prepare(.qwen0_5B) { _ in }

        #expect(states.values.contains(.downloading))
        #expect(states.values.contains(.verifying))
        #expect(await fixture.manager.state(for: .qwen0_5B) == .ready)
        #expect(await fixture.locator.isReady(.qwen0_5B))
        let directory = try await fixture.locator.localModelDirectory(for: .qwen0_5B)
        #expect(directory.lastPathComponent == "Qwen2.5-0.5B-Instruct-4bit")
        #expect(directory.path.contains("/LaoshiModels"))
    }

    @Test func failedVerificationMarksTheModelFailed() async throws {
        let fixture = try DownloadFixture.make(corruptWeights: true)
        defer { fixture.cleanup() }

        do {
            _ = try await fixture.manager.prepare(.qwen0_5B) { _ in }
            Issue.record("Corrupt weights should fail verification")
        } catch {
            #expect(await fixture.manager.state(for: .qwen0_5B) == .failed)
        }
        #expect(await fixture.locator.isReady(.qwen0_5B) == false)
        do {
            _ = try await fixture.locator.localModelDirectory(for: .qwen0_5B)
            Issue.record("Locator should throw until the model is verified")
        } catch let error as ModelLocatorError {
            guard case .notAvailable(let choice) = error else {
                Issue.record("Expected notAvailable, got \(error)")
                return
            }
            #expect(choice == .qwen0_5B)
        }
    }

    @Test func diskSpaceCheckStopsTheDownload() async throws {
        let fixture = try DownloadFixture.make(availableBytes: 1_000)
        defer { fixture.cleanup() }

        do {
            _ = try await fixture.manager.prepare(.qwen0_5B) { _ in }
            Issue.record("Low storage should fail before downloading")
        } catch let error as ModelDownloadError {
            guard case .insufficientStorage = error else {
                Issue.record("Expected insufficient storage, got \(error)")
                return
            }
        }
        #expect(fixture.downloader.calls.isEmpty)
        let state = await fixture.manager.state(for: .qwen0_5B)
        #expect(state == .notDownloaded || state == .failed)
    }

    @Test func offlineFirstLaunchFailsWithoutNetwork() async throws {
        let fixture = try DownloadFixture.make(online: false)
        defer { fixture.cleanup() }

        do {
            _ = try await fixture.manager.prepare(.qwen1_5B) { _ in }
            Issue.record("Offline prepare should fail")
        } catch let error as ModelDownloadError {
            #expect(error == .offline)
        }
        #expect(await fixture.manager.state(for: .qwen1_5B) == .failed)
    }

    @Test func resumeRetriesWithSavedResumeData() async throws {
        let fixture = try DownloadFixture.make()
        defer { fixture.cleanup() }
        fixture.downloader.failOnceWithResumeData = Data("resume-token".utf8)

        do {
            _ = try await fixture.manager.prepare(.qwen0_5B) { _ in }
            Issue.record("The first transfer should stop with resume data")
        } catch let error as ModelDownloadError {
            #expect(error == .connectionLost)
        }

        _ = try await fixture.manager.prepare(.qwen0_5B) { _ in }
        #expect(fixture.downloader.calls.contains(where: { $0.hadResumeData }))
        #expect(await fixture.manager.state(for: .qwen0_5B) == .ready)
    }

    @Test func cachedModelDoesNotCallTheDownloaderAgain() async throws {
        let fixture = try DownloadFixture.make()
        defer { fixture.cleanup() }

        _ = try await fixture.manager.prepare(.qwen0_5B) { _ in }
        let calls = fixture.downloader.calls.count
        _ = try await fixture.manager.prepare(.qwen0_5B) { _ in }
        #expect(fixture.downloader.calls.count == calls)
        #expect(await fixture.locator.isReady(.qwen0_5B))
    }

    @Test func storagePathUsesRepoNameAndStaysOutOfCaches() throws {
        let storage = try ModelStorage.applicationSupport()
        let directory = storage.directory(for: .qwen1_5B)
        #expect(directory.path.contains("/LaoshiModels/Qwen2.5-1.5B-Instruct-4bit"))
        #expect(!directory.path.contains("/Caches/"))
        let values = try storage.rootDirectory.resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(values.isExcludedFromBackup == true)
    }

    @Test func huggingFaceRepoIDsMatchTheShippedModels() {
        #expect(ModelChoice.qwen0_5B.huggingFaceRepoID == "mlx-community/Qwen2.5-0.5B-Instruct-4bit")
        #expect(ModelChoice.qwen1_5B.huggingFaceRepoID == "mlx-community/Qwen2.5-1.5B-Instruct-4bit")
        #expect(ModelChoice.qwen0_5B.huggingFaceRevision == "a5339a4131f135d0fdc6a5c8b5bbed2753bbe0f3")
        #expect(ModelChoice.qwen1_5B.huggingFaceRevision == "8b403126fc14f14cfc99bb4cfa72ecbc129ea677")
        #expect(ModelChoice.allCases.count == 2)
        #expect(ModelChoice.default == .qwen1_5B)
    }

    @Test func freeSpaceRequiresModelSizePlusSafetyMargin() {
        let small: Int64 = 10_000_000
        #expect(ModelStoragePolicy.requiredFreeBytes(forDownloadBytes: small) == small + 300 * 1024 * 1024)

        let large: Int64 = 2_000_000_000
        #expect(ModelStoragePolicy.requiredFreeBytes(forDownloadBytes: large) == large + 400_000_000)

        let message = ModelDownloadError.insufficientStorage(needed: 1_200_000_000, available: 100).errorDescription ?? ""
        #expect(message.contains("safety margin"))
        #expect(message.contains("300 MB"))
        #expect(message.contains("20%"))
    }

    @Test func relaunchAdoptsAnInFlightTaskInsteadOfStartingADuplicate() async throws {
        let fixture = try DownloadFixture.make()
        defer { fixture.cleanup() }
        fixture.downloader.markInFlight("config.json")

        _ = try await fixture.manager.prepare(.qwen0_5B) { _ in }

        #expect(fixture.downloader.adoptedPaths == ["config.json"])
        #expect(!fixture.downloader.startedPaths.contains("config.json"))
        #expect(await fixture.manager.state(for: .qwen0_5B) == .ready)
    }

    @Test func relaunchPicksUpAnAlreadyFinishedOrphanPartial() async throws {
        let fixture = try DownloadFixture.make()
        defer { fixture.cleanup() }

        let storage = ModelStorage(rootDirectory: fixture.root)
        try storage.prepareModelDirectory(for: .qwen0_5B)
        let orphan = storage.partialFileURL(for: .qwen0_5B, path: "config.json")
        try FileManager.default.createDirectory(at: orphan.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fixture.payloads["config.json"]!.write(to: orphan)

        _ = try await fixture.manager.prepare(.qwen0_5B) { _ in }

        #expect(!fixture.downloader.startedPaths.contains("config.json"))
        #expect(storage.fileSize(at: storage.fileURL(for: .qwen0_5B, path: "config.json")) == Int64(fixture.payloads["config.json"]!.count))
        #expect(await fixture.manager.state(for: .qwen0_5B) == .ready)
    }
}

private final class StateLog: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var values: [ModelInstallState] = []

    func append(_ state: ModelInstallState) {
        lock.lock()
        values.append(state)
        lock.unlock()
    }
}

private struct DownloadFixture {
    var root: URL
    var manager: ModelDownloadManager
    var locator: DownloadedModelLocator
    var downloader: MockModelDownloadSession
    var payloads: [String: Data]

    static func make(
        availableBytes: Int64 = 2_000_000_000,
        online: Bool = true,
        corruptWeights: Bool = false
    ) throws -> DownloadFixture {
        let root = FileManager.default.temporaryDirectory.appending(path: "LaoshiModels-\(UUID().uuidString)", directoryHint: .isDirectory)
        let storage = ModelStorage(rootDirectory: root)
        try storage.prepareRoot()

        let weights = Data("abcdefghij".utf8)
        let config = Data(#"{"model":"tiny"}"#.utf8)
        let tokenizer = Data(#"{"tokenizer":true}"#.utf8)
        let payloads = [
            "config.json": config,
            "tokenizer.json": tokenizer,
            "model.safetensors": corruptWeights ? Data("zzzzzzzzzz".utf8) : weights
        ]
        let snapshot = ModelSnapshot(
            choice: .qwen0_5B,
            revision: "main",
            files: [
                remoteFile(path: "config.json", data: config, lfs: false),
                remoteFile(path: "tokenizer.json", data: tokenizer, lfs: false),
                remoteFile(path: "model.safetensors", data: weights, lfs: true)
            ]
        )
        let downloader = MockModelDownloadSession(payloads: payloads)
        let manager = ModelDownloadManager(
            storage: storage,
            catalog: StaticModelCatalog(snapshots: [.qwen0_5B: snapshot]),
            downloader: downloader,
            storageChecker: FixedStorageChecker(bytes: availableBytes),
            reachability: online ? AlwaysOnlineReachability() : AlwaysOfflineReachability()
        )
        return DownloadFixture(
            root: root,
            manager: manager,
            locator: DownloadedModelLocator(storage: storage),
            downloader: downloader,
            payloads: payloads
        )
    }

    func cleanup() {
        try? FileManager.default.removeItem(at: root)
    }

    private static func remoteFile(path: String, data: Data, lfs: Bool) -> ModelRemoteFile {
        if lfs {
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            return ModelRemoteFile(path: path, size: Int64(data.count), sha256: digest, gitSHA1: nil)
        }
        return ModelRemoteFile(path: path, size: Int64(data.count), sha256: nil, gitSHA1: gitBlobSHA1(data))
    }

    private static func gitBlobSHA1(_ data: Data) -> String {
        var hasher = Insecure.SHA1()
        hasher.update(data: Data("blob \(data.count)\0".utf8))
        hasher.update(data: data)
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
