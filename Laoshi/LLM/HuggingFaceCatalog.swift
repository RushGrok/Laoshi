import Foundation

protocol ModelCataloging: Sendable {
    func snapshot(for choice: ModelChoice) async throws -> ModelSnapshot
}

struct HuggingFaceCatalog: ModelCataloging {
    var session: URLSession
    /// When nil, each model uses its pinned `huggingFaceRevision`.
    var revisionOverride: String?

    init(session: URLSession = .shared, revisionOverride: String? = nil) {
        self.session = session
        self.revisionOverride = revisionOverride
    }

    func snapshot(for choice: ModelChoice) async throws -> ModelSnapshot {
        let revision = revisionOverride ?? choice.huggingFaceRevision
        let encodedID = encodePath(choice.huggingFaceRepoID)
        let encodedRevision = encodePath(revision)
        guard let url = URL(string: "https://huggingface.co/api/models/\(encodedID)/tree/\(encodedRevision)?recursive=true") else {
            throw ModelDownloadError.underlying("Invalid Hugging Face repository ID.")
        }

        var request = URLRequest(url: url)
        request.setValue("Laoshi/0.1 (iOS; on-device Chinese tutor)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 30

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw ModelDownloadError.httpStatus(http.statusCode)
        }

        let entries = try JSONDecoder().decode([HuggingFaceTreeEntry].self, from: data)
        let files = entries.compactMap { entry -> ModelRemoteFile? in
            guard entry.type == "file" else { return nil }
            guard !Self.ignoredPaths.contains(entry.path) else { return nil }
            return ModelRemoteFile(
                path: entry.path,
                size: entry.lfs?.size ?? entry.size,
                sha256: entry.lfs?.oid,
                gitSHA1: entry.lfs == nil ? entry.oid : nil
            )
        }

        guard files.contains(where: { $0.path.hasSuffix(".safetensors") }),
              files.contains(where: { $0.path == "config.json" })
        else {
            throw ModelDownloadError.verificationFailed("The model repository is missing config or weight files.")
        }

        return ModelSnapshot(choice: choice, revision: revision, files: files.sorted { $0.path < $1.path })
    }

    static let ignoredPaths: Set<String> = [".gitattributes", "README.md"]

    private func encodePath(_ path: String) -> String {
        path.split(separator: "/", omittingEmptySubsequences: false)
            .map { String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0) }
            .joined(separator: "/")
    }
}

private struct HuggingFaceTreeEntry: Decodable {
    var type: String
    var oid: String
    var size: Int64
    var path: String
    var lfs: LFS?

    struct LFS: Decodable {
        var oid: String
        var size: Int64
    }
}

struct StaticModelCatalog: ModelCataloging {
    var snapshots: [ModelChoice: ModelSnapshot]

    func snapshot(for choice: ModelChoice) async throws -> ModelSnapshot {
        guard let snapshot = snapshots[choice] else {
            throw ModelDownloadError.underlying("No catalog entry for \(choice.rawValue).")
        }
        return snapshot
    }
}
