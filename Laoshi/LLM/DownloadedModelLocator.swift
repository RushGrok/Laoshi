import Foundation

/// Production locator. Returns a verified Application Support directory and never touches the network.
public struct DownloadedModelLocator: ModelLocator {
    private let storage: ModelStorage

    public init(storageRoot: URL) {
        self.storage = ModelStorage(rootDirectory: storageRoot)
    }

    init(storage: ModelStorage) {
        self.storage = storage
    }

    public static func makeDefault() throws -> DownloadedModelLocator {
        DownloadedModelLocator(storage: try ModelStorage.applicationSupport())
    }

    public func localModelDirectory(for choice: ModelChoice) async throws -> URL {
        guard await isReady(choice) else {
            throw ModelLocatorError.notAvailable(choice)
        }
        return storage.directory(for: choice)
    }

    public func isReady(_ choice: ModelChoice) async -> Bool {
        ModelVerifier.isReadyLocally(choice: choice, storage: storage)
    }
}
