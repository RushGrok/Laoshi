import Foundation

/// Identifies one background download so a relaunched app can adopt the in-flight task.
struct DownloadTaskIdentity: Hashable, Sendable, Codable {
    var choice: ModelChoice
    var revision: String
    var path: String

    var taskDescription: String {
        let data = (try? JSONEncoder().encode(self)) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    static func parse(_ description: String?) -> DownloadTaskIdentity? {
        guard let description, let data = description.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(DownloadTaskIdentity.self, from: data)
    }
}

/// Places finished background files and resume data after the app is killed mid-download.
struct BackgroundDownloadRecovery: Sendable {
    var storage: ModelStorage

    func moveFinishedDownload(from location: URL, identity: DownloadTaskIdentity) throws -> URL {
        try storage.prepareModelDirectory(for: identity.choice)
        let destination = storage.partialFileURL(for: identity.choice, path: identity.path)
        try FileManager.default.createDirectory(
            at: destination.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: location, to: destination)
        return destination
    }

    func persistResumeData(_ data: Data, identity: DownloadTaskIdentity) throws {
        try storage.prepareModelDirectory(for: identity.choice)
        try storage.saveResumeData(data, for: identity.choice, path: identity.path)
    }
}
