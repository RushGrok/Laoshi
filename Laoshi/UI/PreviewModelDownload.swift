import Foundation

enum PreviewModelDownload {
    @MainActor
    static var controller: ModelDownloadController {
        let root = FileManager.default.temporaryDirectory.appending(path: "LaoshiPreviewModels", directoryHint: .isDirectory)
        let storage = ModelStorage(rootDirectory: root)
        return ModelDownloadController(
            manager: ModelDownloadManager(
                storage: storage,
                catalog: StaticModelCatalog(snapshots: [:]),
                downloader: MockModelDownloadSession(payloads: [:]),
                storageChecker: FixedStorageChecker(bytes: 2_000_000_000),
                reachability: AlwaysOfflineReachability()
            ),
            locator: DownloadedModelLocator(storage: storage),
            defaults: UserDefaults(suiteName: "laoshi.preview") ?? .standard,
            speaker: SilentSpeechPlayer(),
            recommendsSmallModel: false
        )
    }
}

@MainActor
private final class SilentSpeechPlayer: SpeechPlaying {
    var isSpeaking: Bool { false }
    var spokenText: String { "" }

    func speak(_ segments: [SpokenSegment], chineseVoice: ChineseVoice, rate: Float) async {
        _ = segments
        _ = chineseVoice
        _ = rate
    }

    func stopSpeaking() {}
}
