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

/// Background URLSession downloader. Survives app suspension and adopts tasks after relaunch.
final class BackgroundModelDownloader: NSObject, ModelFileDownloading, URLSessionDownloadDelegate, @unchecked Sendable {
    static let sessionIdentifier = "\(Bundle.main.bundleIdentifier ?? "com.example.laoshi").model-download"

    private struct State: @unchecked Sendable {
        var continuations: [Int: CheckedContinuation<DownloadTransferResult, Error>] = [:]
        var progressHandlers: [Int: @Sendable (Int64) -> Void] = [:]
        var finishedFiles: [Int: URL] = [:]
        var identities: [Int: DownloadTaskIdentity] = [:]
        var runningTasks: [DownloadTaskIdentity: URLSessionDownloadTask] = [:]
        var backgroundCompletion: (() -> Void)?
        var didAdoptExistingTasks = false
    }

    private let state = Mutex(State())
    private let recovery: BackgroundDownloadRecovery
    private var session: URLSession!

    init(storage: ModelStorage) {
        self.recovery = BackgroundDownloadRecovery(storage: storage)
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
        state.withLock { $0.backgroundCompletion = completionHandler }
    }

    func download(
        file: ModelRemoteFile,
        repositoryID: String,
        revision: String,
        resumeData: Data?,
        progress: @escaping @Sendable (Int64) -> Void
    ) async throws -> DownloadTransferResult {
        guard let choice = ModelChoice.allCases.first(where: { $0.huggingFaceRepoID == repositoryID }) else {
            throw ModelDownloadError.underlying("Unknown model repository \(repositoryID).")
        }
        let identity = DownloadTaskIdentity(choice: choice, revision: revision, path: file.path)
        await adoptExistingTasksIfNeeded()

        let task: URLSessionDownloadTask
        if let existing = existingTask(for: identity) {
            task = existing
        } else if let resumeData, !resumeData.isEmpty {
            task = session.downloadTask(withResumeData: resumeData)
            task.taskDescription = identity.taskDescription
        } else {
            guard let url = Self.resolveURL(repositoryID: repositoryID, revision: revision, path: file.path) else {
                throw ModelDownloadError.underlying("Invalid Hugging Face download URL.")
            }
            var request = URLRequest(url: url)
            request.setValue("Laoshi/0.1 (iOS; on-device Chinese tutor)", forHTTPHeaderField: "User-Agent")
            task = session.downloadTask(with: request)
            task.taskDescription = identity.taskDescription
        }

        return try await withCheckedThrowingContinuation { continuation in
            state.withLock { state in
                state.continuations[task.taskIdentifier] = continuation
                state.progressHandlers[task.taskIdentifier] = progress
                state.identities[task.taskIdentifier] = identity
                state.runningTasks[identity] = task
            }
            if task.state == .suspended {
                task.resume()
            }
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let handler = state.withLock { $0.progressHandlers[downloadTask.taskIdentifier] }
        handler?(totalBytesWritten)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let identity = identity(for: downloadTask)
        let destination: URL
        if let identity {
            do {
                destination = try recovery.moveFinishedDownload(from: location, identity: identity)
            } catch {
                destination = location
            }
        } else {
            destination = location
        }
        state.withLock { $0.finishedFiles[downloadTask.taskIdentifier] = destination }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let (continuation, finished, identity) = state.withLock { state -> (CheckedContinuation<DownloadTransferResult, Error>?, URL?, DownloadTaskIdentity?) in
            let continuation = state.continuations.removeValue(forKey: task.taskIdentifier)
            state.progressHandlers.removeValue(forKey: task.taskIdentifier)
            let finished = state.finishedFiles.removeValue(forKey: task.taskIdentifier)
            let identity = state.identities.removeValue(forKey: task.taskIdentifier) ?? DownloadTaskIdentity.parse(task.taskDescription)
            if let identity {
                state.runningTasks.removeValue(forKey: identity)
            }
            return (continuation, finished, identity)
        }

        if let error {
            let resume = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data
            if continuation == nil {
                if let identity, let resume {
                    try? recovery.persistResumeData(resume, identity: identity)
                }
                return
            }
            if let resume {
                continuation?.resume(throwing: DownloadResumeError(resumeData: resume, underlying: error))
            } else {
                continuation?.resume(throwing: ModelDownloadError.from(error))
            }
            return
        }

        if let http = task.response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            continuation?.resume(throwing: ModelDownloadError.httpStatus(http.statusCode))
            return
        }

        guard let continuation else {
            // Orphan finished after relaunch. The file is already in .partial for the verifier.
            return
        }

        guard let finished else {
            continuation.resume(throwing: ModelDownloadError.underlying("The download finished without a file."))
            return
        }
        continuation.resume(returning: DownloadTransferResult(fileURL: finished, resumeData: nil))
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        let completion = state.withLock { state -> (() -> Void)? in
            let completion = state.backgroundCompletion
            state.backgroundCompletion = nil
            return completion
        }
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

    private func adoptExistingTasksIfNeeded() async {
        let alreadyAdopted = state.withLock { $0.didAdoptExistingTasks }
        guard !alreadyAdopted else { return }

        let tasks = await session.allTasks
        state.withLock { state in
            for task in tasks {
                guard let downloadTask = task as? URLSessionDownloadTask,
                      let identity = DownloadTaskIdentity.parse(downloadTask.taskDescription)
                else {
                    continue
                }
                state.identities[downloadTask.taskIdentifier] = identity
                state.runningTasks[identity] = downloadTask
            }
            state.didAdoptExistingTasks = true
        }
    }

    private func existingTask(for identity: DownloadTaskIdentity) -> URLSessionDownloadTask? {
        state.withLock { state in
            guard let task = state.runningTasks[identity] else { return nil }
            switch task.state {
            case .running, .suspended:
                return task
            default:
                state.runningTasks.removeValue(forKey: identity)
                return nil
            }
        }
    }

    private func identity(for task: URLSessionTask) -> DownloadTaskIdentity? {
        let stored = state.withLock { $0.identities[task.taskIdentifier] }
        return stored ?? DownloadTaskIdentity.parse(task.taskDescription)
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
        var adoptedInFlight: Bool
    }

    private struct State: Sendable {
        var calls: [Call] = []
        var failOnceWithResumeData: Data?
        var failOnceWith: ModelDownloadError?
        var inFlightPaths: Set<String> = []
        var startedPaths: [String] = []
        var adoptedPaths: [String] = []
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

    var startedPaths: [String] {
        state.withLock { $0.startedPaths }
    }

    var adoptedPaths: [String] {
        state.withLock { $0.adoptedPaths }
    }

    var failOnceWithResumeData: Data? {
        get { state.withLock { $0.failOnceWithResumeData } }
        set { state.withLock { $0.failOnceWithResumeData = newValue } }
    }

    var failOnceWith: ModelDownloadError? {
        get { state.withLock { $0.failOnceWith } }
        set { state.withLock { $0.failOnceWith = newValue } }
    }

    func markInFlight(_ path: String) {
        state.withLock { state in
            _ = state.inFlightPaths.insert(path)
        }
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
        let adopted = state.withLock { state -> Bool in
            let adopted = state.inFlightPaths.contains(file.path)
            state.calls.append(Call(path: file.path, hadResumeData: resumeData != nil, adoptedInFlight: adopted))
            if adopted {
                state.inFlightPaths.remove(file.path)
                state.adoptedPaths.append(file.path)
            } else {
                state.startedPaths.append(file.path)
            }
            return adopted
        }

        let (resumeFailure, failure) = state.withLock { state -> (Data?, ModelDownloadError?) in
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
        try payload.write(to: url, options: .atomic)
        progress(Int64(payload.count))
        _ = adopted
        return DownloadTransferResult(fileURL: url, resumeData: nil)
    }
}
