import Foundation
import Synchronization

struct DownloadTransferResult: Sendable {
    var fileURL: URL
    var resumeData: Data?
}

protocol ModelFileDownloading: Sendable {
    func download(
        file: ModelRemoteFile,
        repositoryID: String,
        revision: String,
        resumeData: Data?,
        progress: @escaping @Sendable (Int64) -> Void
    ) async throws -> DownloadTransferResult
}

/// Background URLSession downloader. Survives app suspension and resumes from saved resume data.
final class BackgroundModelDownloader: NSObject, ModelFileDownloading, URLSessionDownloadDelegate, @unchecked Sendable {
    static let sessionIdentifier = "com.coltonsullivan.laoshi.model-download"

    private let lock = NSLock()
    private var session: URLSession!
    private var continuations: [Int: CheckedContinuation<DownloadTransferResult, Error>] = [:]
    private var progressHandlers: [Int: @Sendable (Int64) -> Void] = [:]
    private var finishedFiles: [Int: URL] = [:]
    private var backgroundCompletion: (() -> Void)?

    override init() {
        super.init()
        let configuration = URLSessionConfiguration.background(withIdentifier: Self.sessionIdentifier)
        configuration.sessionSendsLaunchEvents = true
        configuration.isDiscretionary = false
        configuration.waitsForConnectivity = true
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 60 * 60 * 12
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }

    func handleBackgroundEvents(completionHandler: @escaping () -> Void) {
        lock.lock()
        backgroundCompletion = completionHandler
        lock.unlock()
    }

    func download(
        file: ModelRemoteFile,
        repositoryID: String,
        revision: String,
        resumeData: Data?,
        progress: @escaping @Sendable (Int64) -> Void
    ) async throws -> DownloadTransferResult {
        let task: URLSessionDownloadTask
        if let resumeData, !resumeData.isEmpty {
            task = session.downloadTask(withResumeData: resumeData)
        } else {
            guard let url = Self.resolveURL(repositoryID: repositoryID, revision: revision, path: file.path) else {
                throw ModelDownloadError.underlying("Invalid Hugging Face download URL.")
            }
            var request = URLRequest(url: url)
            request.setValue("Laoshi/0.1 (iOS; on-device Chinese tutor)", forHTTPHeaderField: "User-Agent")
            task = session.downloadTask(with: request)
        }

        return try await withCheckedThrowingContinuation { continuation in
            lock.lock()
            continuations[task.taskIdentifier] = continuation
            progressHandlers[task.taskIdentifier] = progress
            lock.unlock()
            task.resume()
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        lock.lock()
        let handler = progressHandlers[downloadTask.taskIdentifier]
        lock.unlock()
        handler?(totalBytesWritten)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let copy = FileManager.default.temporaryDirectory.appending(path: "laoshi-download-\(downloadTask.taskIdentifier)-\(UUID().uuidString)")
        try? FileManager.default.removeItem(at: copy)
        try? FileManager.default.copyItem(at: location, to: copy)
        lock.lock()
        finishedFiles[downloadTask.taskIdentifier] = copy
        lock.unlock()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let continuation = continuations.removeValue(forKey: task.taskIdentifier)
        progressHandlers.removeValue(forKey: task.taskIdentifier)
        let finished = finishedFiles.removeValue(forKey: task.taskIdentifier)
        lock.unlock()

        guard let continuation else { return }

        if let error {
            let resume = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data
            if let resume {
                continuation.resume(throwing: DownloadResumeError(resumeData: resume, underlying: error))
            } else {
                continuation.resume(throwing: ModelDownloadError.from(error))
            }
            return
        }

        if let http = task.response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            continuation.resume(throwing: ModelDownloadError.httpStatus(http.statusCode))
            return
        }

        guard let finished else {
            continuation.resume(throwing: ModelDownloadError.underlying("The download finished without a file."))
            return
        }
        continuation.resume(returning: DownloadTransferResult(fileURL: finished, resumeData: nil))
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        lock.lock()
        let completion = backgroundCompletion
        backgroundCompletion = nil
        lock.unlock()
        DispatchQueue.main.async {
            completion?()
        }
    }

    static func resolveURL(repositoryID: String, revision: String, path: String) -> URL? {
        func encode(_ value: String) -> String {
            value.split(separator: "/", omittingEmptySubsequences: false)
                .map { String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0) }
                .joined(separator: "/")
        }
        return URL(string: "https://huggingface.co/\(encode(repositoryID))/resolve/\(encode(revision))/\(encode(path))")
    }
}

struct DownloadResumeError: Error {
    var resumeData: Data
    var underlying: Error
}

/// Test double that records resume data and writes deterministic payloads.
final class MockModelDownloadSession: ModelFileDownloading, @unchecked Sendable {
    struct Call: Equatable, Sendable {
        var path: String
        var hadResumeData: Bool
    }

    private struct State: Sendable {
        var calls: [Call] = []
        var failOnceWithResumeData: Data?
        var failOnceWith: ModelDownloadError?
    }

    private let state: Mutex<State>
    var payloads: [String: Data]

    init(payloads: [String: Data]) {
        self.payloads = payloads
        self.state = Mutex(State())
    }

    var calls: [Call] {
        state.withLock { $0.calls }
    }

    var failOnceWithResumeData: Data? {
        get { state.withLock { $0.failOnceWithResumeData } }
        set { state.withLock { $0.failOnceWithResumeData = newValue } }
    }

    var failOnceWith: ModelDownloadError? {
        get { state.withLock { $0.failOnceWith } }
        set { state.withLock { $0.failOnceWith = newValue } }
    }

    func download(
        file: ModelRemoteFile,
        repositoryID: String,
        revision: String,
        resumeData: Data?,
        progress: @escaping @Sendable (Int64) -> Void
    ) async throws -> DownloadTransferResult {
        _ = repositoryID
        _ = revision
        let (resumeFailure, failure) = state.withLock { state -> (Data?, ModelDownloadError?) in
            state.calls.append(Call(path: file.path, hadResumeData: resumeData != nil))
            let resumeFailure = state.failOnceWithResumeData
            state.failOnceWithResumeData = nil
            let failure = state.failOnceWith
            state.failOnceWith = nil
            return (resumeFailure, failure)
        }

        if let resumeFailure {
            throw DownloadResumeError(resumeData: resumeFailure, underlying: URLError(.networkConnectionLost))
        }
        if let failure {
            throw failure
        }
        guard let payload = payloads[file.path] else {
            throw ModelDownloadError.incompleteFile(file.path)
        }

        let url = FileManager.default.temporaryDirectory.appending(path: "mock-\(UUID().uuidString)-\(file.path.replacingOccurrences(of: "/", with: "_"))")
        let start = resumeData == nil ? 0 : min(payload.count, 4)
        let slice = payload.dropFirst(resumeData == nil ? 0 : start)
        // Resume path still writes the full payload; the manager treats a finished transfer as complete.
        _ = slice
        try payload.write(to: url, options: .atomic)
        progress(Int64(payload.count))
        return DownloadTransferResult(fileURL: url, resumeData: nil)
    }
}
