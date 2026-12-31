import Foundation

protocol ModelCataloging: Sendable {
    func snapshot(for model: ModelChoice) async throws -> ModelSnapshot
}

/// Reads the Hugging Face file list so the download manager can resume, size, and verify files.
struct HuggingFaceCatalog: ModelCataloging {
    var session: URLSession
    var revision: String

    init(session: URLSession = .shared, revision: String = "main") {
        self.session = session
        self.revision = revision
    }

    func snapshot(for model: ModelChoice) async throws -> ModelSnapshot {
        guard let url = HuggingFaceURL.tree(repositoryID: model.huggingFaceID, revision: revision) else {
            throw ModelDownloadError.invalidRepository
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

        guard files.contains(where: { $0.path.hasSuffix(".safetensors") }) else {
            throw ModelDownloadError.verificationFailed("The model repository is missing weight files.")
        }

        return ModelSnapshot(model: model, revision: revision, files: files.sorted { $0.path < $1.path })
    }

    static let ignoredPaths: Set<String> = [".gitattributes", "README.md"]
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

    func snapshot(for model: ModelChoice) async throws -> ModelSnapshot {
        guard let snapshot = snapshots[model] else {
            throw ModelDownloadError.invalidRepository
        }
        return snapshot
    }
}
