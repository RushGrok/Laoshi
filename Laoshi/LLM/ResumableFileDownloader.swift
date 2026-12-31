import Foundation
import Synchronization

protocol ModelFileDownloading: Sendable {
    func download(
        file: ModelRemoteFile,
        repositoryID: String,
        revision: String,
        to destination: URL,
        resumeFrom: Int64,
        progress: @escaping @Sendable (Int64) -> Void
    ) async throws
}

/// Downloads one Hugging Face file and resumes from a partial file with a Range request.
struct ResumableFileDownloader: ModelFileDownloading {
    var session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func download(
        file: ModelRemoteFile,
        repositoryID: String,
        revision: String,
        to destination: URL,
        resumeFrom: Int64,
        progress: @escaping @Sendable (Int64) -> Void
    ) async throws {
        guard let url = HuggingFaceURL.resolve(repositoryID: repositoryID, revision: revision, path: file.path) else {
            throw ModelDownloadError.invalidRepository
        }

        var request = URLRequest(url: url)
        request.setValue("Laoshi/0.1 (iOS; on-device Chinese tutor)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 60
        if resumeFrom > 0 {
            request.setValue("bytes=\(resumeFrom)-", forHTTPHeaderField: "Range")
        }

        let observer = DownloadProgressObserver { written in
            progress(resumeFrom + written)
        }
        let (tempURL, response) = try await session.download(for: request, delegate: observer)
        guard let http = response as? HTTPURLResponse else {
            throw ModelDownloadError.underlying("The download response was not HTTP.")
        }

        let fileManager = FileManager.default
        try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)

        switch http.statusCode {
        case 206:
            try appendFile(tempURL, to: destination, startingAt: resumeFrom)
        case 200:
            if fileManager.fileExists(atPath: destination.path) {
                try fileManager.removeItem(at: destination)
            }
            try fileManager.moveItem(at: tempURL, to: destination)
        case 416:
            let existing = ((try? FileManager.default.attributesOfItem(atPath: destination.path)[.size] as? NSNumber)?.int64Value) ?? 0
            if existing == file.size {
                progress(file.size)
                return
            }
            throw ModelDownloadError.httpStatus(416)
        default:
            throw ModelDownloadError.httpStatus(http.statusCode)
        }

        let written = ((try? FileManager.default.attributesOfItem(atPath: destination.path)[.size] as? NSNumber)?.int64Value) ?? 0
        progress(written)
        if written != file.size {
            throw ModelDownloadError.incompleteFile(file.path)
        }
    }

    private func appendFile(_ source: URL, to destination: URL, startingAt offset: Int64) throws {
        let fileManager = FileManager.default
        if !fileManager.fileExists(atPath: destination.path) {
            fileManager.createFile(atPath: destination.path, contents: nil)
        }
        let reader = try FileHandle(forReadingFrom: source)
        defer { try? reader.close() }
        let writer = try FileHandle(forUpdating: destination)
        defer { try? writer.close() }
        try writer.seek(toOffset: UInt64(offset))
        while true {
            let chunk = try reader.read(upToCount: 1024 * 1024) ?? Data()
            if chunk.isEmpty { break }
            try writer.write(contentsOf: chunk)
        }
    }
}

enum HuggingFaceURL {
    static func resolve(repositoryID: String, revision: String, path: String) -> URL? {
        let encodedID = encodePath(repositoryID)
        let encodedRevision = encodePath(revision)
        let encodedPath = encodePath(path)
        return URL(string: "https://huggingface.co/\(encodedID)/resolve/\(encodedRevision)/\(encodedPath)")
    }

    static func tree(repositoryID: String, revision: String) -> URL? {
        let encodedID = encodePath(repositoryID)
        let encodedRevision = encodePath(revision)
        return URL(string: "https://huggingface.co/api/models/\(encodedID)/tree/\(encodedRevision)?recursive=true")
    }

    private static func encodePath(_ path: String) -> String {
        path.split(separator: "/", omittingEmptySubsequences: false)
            .map { component in
                String(component).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String(component)
            }
            .joined(separator: "/")
    }
}

private final class DownloadProgressObserver: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let onProgress: @Sendable (Int64) -> Void

    init(onProgress: @escaping @Sendable (Int64) -> Void) {
        self.onProgress = onProgress
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        onProgress(totalBytesWritten)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // The async download(for:delegate:) API owns the finished file.
    }
}

/// Test downloader that writes deterministic bytes and records resume offsets.
final class RecordingFileDownloader: ModelFileDownloading, @unchecked Sendable {
    struct Call: Equatable {
        var path: String
        var resumeFrom: Int64
    }

    private struct State: Sendable {
        var calls: [Call] = []
        var failOnceWith: ModelDownloadError?
    }

    private let state: Mutex<State>
    var payloads: [String: Data]

    var calls: [Call] {
        state.withLock { $0.calls }
    }

    init(payloads: [String: Data], failOnceWith: ModelDownloadError? = nil) {
        self.payloads = payloads
        self.state = Mutex(State(failOnceWith: failOnceWith))
    }

    func download(
        file: ModelRemoteFile,
        repositoryID: String,
        revision: String,
        to destination: URL,
        resumeFrom: Int64,
        progress: @escaping @Sendable (Int64) -> Void
    ) async throws {
        _ = repositoryID
        _ = revision

        let failure = state.withLock { state -> ModelDownloadError? in
            state.calls.append(Call(path: file.path, resumeFrom: resumeFrom))
            let failure = state.failOnceWith
            state.failOnceWith = nil
            return failure
        }

        if let failure {
            throw failure
        }

        guard let payload = payloads[file.path] else {
            throw ModelDownloadError.incompleteFile(file.path)
        }

        let fileManager = FileManager.default
        try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)

        var data = Data()
        if resumeFrom > 0, let existing = try? Data(contentsOf: destination) {
            data = existing.prefix(Int(resumeFrom))
        }
        if data.count < payload.count {
            data.append(payload.dropFirst(data.count))
        }
        try data.write(to: destination, options: .atomic)
        progress(Int64(data.count))
    }
}
