import Foundation
import Testing
@testable import Laoshi

struct BackgroundDownloadRecoveryTests {
    @Test func taskDescriptionRoundTripsChoiceRevisionAndPath() throws {
        let identity = DownloadTaskIdentity(
            choice: .qwen1_5B,
            revision: ModelChoice.qwen1_5B.huggingFaceRevision,
            path: "model.safetensors"
        )
        let parsed = try #require(DownloadTaskIdentity.parse(identity.taskDescription))
        #expect(parsed == identity)
    }

    @Test func finishedOrphanMovesIntoTheModelPartialDirectory() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "LaoshiModels-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }
        let storage = ModelStorage(rootDirectory: root)
        let recovery = BackgroundDownloadRecovery(storage: storage)
        let identity = DownloadTaskIdentity(
            choice: .qwen0_5B,
            revision: ModelChoice.qwen0_5B.huggingFaceRevision,
            path: "config.json"
        )

        let source = FileManager.default.temporaryDirectory.appending(path: "orphan-\(UUID().uuidString)")
        try Data(#"{"model":"tiny"}"#.utf8).write(to: source)

        let destination = try recovery.moveFinishedDownload(from: source, identity: identity)
        #expect(destination == storage.partialFileURL(for: .qwen0_5B, path: "config.json"))
        #expect(FileManager.default.fileExists(atPath: destination.path))
        #expect(!FileManager.default.fileExists(atPath: source.path))
    }

    @Test func failedOrphanPersistsResumeData() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "LaoshiModels-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }
        let storage = ModelStorage(rootDirectory: root)
        let recovery = BackgroundDownloadRecovery(storage: storage)
        let identity = DownloadTaskIdentity(
            choice: .qwen1_5B,
            revision: ModelChoice.qwen1_5B.huggingFaceRevision,
            path: "model.safetensors"
        )
        let resume = Data("resume-after-kill".utf8)

        try recovery.persistResumeData(resume, identity: identity)
        #expect(storage.loadResumeData(for: .qwen1_5B, path: "model.safetensors") == resume)
    }
}
