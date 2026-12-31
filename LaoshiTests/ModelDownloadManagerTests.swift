import CryptoKit
import Foundation
import Testing
@testable import Laoshi

@Suite(.serialized)
struct ModelDownloadManagerTests {
    @Test func resumeUsesBytesAlreadyOnDisk() async throws {
        let fixture = try DownloadFixture.make()
        defer { fixture.cleanup() }

        let partial = fixture.storage.partialFileURL(for: .qwen0_5B, path: "weights.bin")
        try FileManager.default.createDirectory(at: partial.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fixture.payloads["weights.bin"]!.prefix(4).write(to: partial)

        _ = try await fixture.manager.prepare(.qwen0_5B) { _ in }

        let resumeCalls = fixture.downloader.calls.filter { $0.path == "weights.bin" }
        #expect(resumeCalls.contains(where: { $0.resumeFrom == 4 }))
        #expect(await fixture.manager.isInstalled(.qwen0_5B))
        let installed = try Data(contentsOf: fixture.storage.fileURL(for: .qwen0_5B, path: "weights.bin"))
        #expect(installed == fixture.payloads["weights.bin"])
    }

    @Test func verificationRejectsACorruptFileAndDoesNotMarkInstalled() async throws {
        let fixture = try DownloadFixture.make(corruptWeights: true)
        defer { fixture.cleanup() }

        do {
            _ = try await fixture.manager.prepare(.qwen0_5B) { _ in }
            Issue.record("Corrupt weights should fail verification")
        } catch let error as ModelDownloadError {
            switch error {
            case .verificationFailed, .incompleteFile:
                break
            default:
                Issue.record("Unexpected download error: \(error)")
            }
        }

        #expect(await fixture.manager.isInstalled(.qwen0_5B) == false)
    }

    @Test func storageCheckStopsTheDownloadBeforeAnyBytesAreFetched() async throws {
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
    }

    @Test func offlineCheckAsksTheUserToRetry() async throws {
        let fixture = try DownloadFixture.make(online: false)
        defer { fixture.cleanup() }

        do {
            _ = try await fixture.manager.prepare(.qwen0_5B) { _ in }
            Issue.record("Offline prepare should fail")
        } catch let error as ModelDownloadError {
            #expect(error == .offline)
        }
    }

    @Test func switchingModelsKeepsOnlyTheSelectedModelByDefault() async throws {
        let fixture = try DownloadFixture.make(includeSecondModel: true)
        defer { fixture.cleanup() }

        _ = try await fixture.manager.prepare(.qwen0_5B) { _ in }
        #expect(await fixture.manager.isInstalled(.qwen0_5B))

        _ = try await fixture.manager.prepare(.qwen1_5B) { _ in }
        #expect(await fixture.manager.isInstalled(.qwen1_5B))
        #expect(await fixture.manager.isInstalled(.qwen0_5B) == false)
        #expect(FileManager.default.fileExists(atPath: fixture.storage.directory(for: .qwen0_5B).path) == false)
    }

    @Test func keepOtherModelsLeavesThePreviousDownloadOnDisk() async throws {
        let fixture = try DownloadFixture.make(includeSecondModel: true, keepOtherModels: true)
        defer { fixture.cleanup() }

        _ = try await fixture.manager.prepare(.qwen0_5B) { _ in }
        _ = try await fixture.manager.prepare(.qwen1_5B) { _ in }

        #expect(await fixture.manager.isInstalled(.qwen0_5B))
        #expect(await fixture.manager.isInstalled(.qwen1_5B))
    }

    @Test func offloadDeletesTheModelAndASecondPrepareDownloadsAgain() async throws {
        let fixture = try DownloadFixture.make()
        defer { fixture.cleanup() }

        _ = try await fixture.manager.prepare(.qwen0_5B) { _ in }
        #expect(await fixture.manager.byteCount(of: .qwen0_5B) > 0)

        try await fixture.manager.offload(.qwen0_5B)
        #expect(await fixture.manager.isInstalled(.qwen0_5B) == false)
        #expect(await fixture.manager.byteCount(of: .qwen0_5B) == 0)

        let callsBefore = fixture.downloader.calls.count
        _ = try await fixture.manager.prepare(.qwen0_5B) { _ in }
        #expect(fixture.downloader.calls.count > callsBefore)
        #expect(await fixture.manager.isInstalled(.qwen0_5B))
    }

    @Test func alreadyInstalledModelDoesNotDownloadAgain() async throws {
        let fixture = try DownloadFixture.make()
        defer { fixture.cleanup() }

        _ = try await fixture.manager.prepare(.qwen0_5B) { _ in }
        let callsAfterFirst = fixture.downloader.calls.count
        _ = try await fixture.manager.prepare(.qwen0_5B) { _ in }
        #expect(fixture.downloader.calls.count == callsAfterFirst)
    }

    @Test func storageLivesOutsideCachesAndIsExcludedFromBackup() throws {
        let storage = try ModelStorage.applicationSupport()
        #expect(storage.rootDirectory.path.localizedCaseInsensitiveContains("Application Support") || storage.rootDirectory.path.contains("Application"))
        #expect(!storage.rootDirectory.path.contains("/Caches/"))

        let values = try storage.rootDirectory.resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(values.isExcludedFromBackup == true)
    }
}

private struct DownloadFixture {
    var root: URL
    var storage: ModelStorage
    var manager: ModelDownloadManager
    var downloader: RecordingFileDownloader
    var payloads: [String: Data]

    static func make(
        availableBytes: Int64 = 2_000_000_000,
        online: Bool = true,
        corruptWeights: Bool = false,
        includeSecondModel: Bool = false,
        keepOtherModels: Bool = false
    ) throws -> DownloadFixture {
        let root = FileManager.default.temporaryDirectory.appending(path: "LaoshiDownloadTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        let storage = ModelStorage(rootDirectory: root)
        try storage.prepareRoot()

        let weights = Data("abcdefghij".utf8)
        let config = Data(#"{"model":"tiny"}"#.utf8)
        var payloads = [
            "weights.bin": corruptWeights ? Data("zzzzzzzzzz".utf8) : weights,
            "config.json": config
        ]

        let snapshot05 = ModelSnapshot(
            model: .qwen0_5B,
            revision: "main",
            files: [
                remoteFile(path: "config.json", data: config, lfs: false),
                remoteFile(path: "weights.bin", data: weights, lfs: true)
            ]
        )

        var snapshots: [ModelChoice: ModelSnapshot] = [.qwen0_5B: snapshot05]
        if includeSecondModel {
            let weights15 = Data("1234567890ABC".utf8)
            payloads["weights-1.5.bin"] = weights15
            snapshots[.qwen1_5B] = ModelSnapshot(
                model: .qwen1_5B,
                revision: "main",
                files: [
                    remoteFile(path: "config.json", data: config, lfs: false),
                    remoteFile(path: "weights-1.5.bin", data: weights15, lfs: true)
                ]
            )
        }

        let downloader = RecordingFileDownloader(payloads: payloads)
        let manager = ModelDownloadManager(
            storage: storage,
            catalog: StaticModelCatalog(snapshots: snapshots),
            downloader: downloader,
            storageChecker: FixedStorageChecker(bytes: availableBytes),
            reachability: online ? AlwaysOnlineReachability() : AlwaysOfflineReachability(),
            keepOtherModels: keepOtherModels
        )

        return DownloadFixture(
            root: root,
            storage: storage,
            manager: manager,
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
        return ModelRemoteFile(
            path: path,
            size: Int64(data.count),
            sha256: nil,
            gitSHA1: gitBlobSHA1(data)
        )
    }

    private static func gitBlobSHA1(_ data: Data) -> String {
        var hasher = Insecure.SHA1()
        hasher.update(data: Data("blob \(data.count)\0".utf8))
        hasher.update(data: data)
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
