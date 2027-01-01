import SwiftData
import SwiftUI

@main
struct LaoshiApp: App {
    @UIApplicationDelegateAdaptor(BackgroundDownloadDelegate.self) private var downloadDelegate
    @State private var session = AppSession()

    private let container: ModelContainer

    init() {
        container = LaoshiStore.makeAppContainer()
    }

    var body: some Scene {
        WindowGroup {
            ContentView(
                tutor: session.tutor,
                conversation: session.conversation,
                downloads: session.downloads
            )
        }
        .modelContainer(container)
    }
}

@MainActor
@Observable
final class AppSession {
    let tutor: TutorEngine
    let conversation: VoiceConversationSession
    let downloads: ModelDownloadController
    private let backgroundDownloader: BackgroundModelDownloader

    init() {
        let tutor = TutorEngine(
            llm: MockLLMService(),
            attention: MockAttentionService(),
            restorePersistedLevel: true
        )
        self.tutor = tutor
        let runningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        self.conversation = VoiceConversationSession(
            tutor: tutor,
            speakGreetingOnStart: !runningTests,
            usesLiveAudio: !runningTests
        )

        let downloader = BackgroundModelDownloader()
        self.backgroundDownloader = downloader
        let downloads: ModelDownloadController
        if let storage = try? ModelStorage.applicationSupport() {
            let manager = ModelDownloadManager(storage: storage, downloader: downloader)
            let locator = DownloadedModelLocator(storage: storage)
            downloads = ModelDownloadController(manager: manager, locator: locator)
        } else {
            let fallbackRoot = FileManager.default.temporaryDirectory.appending(path: "LaoshiModels", directoryHint: .isDirectory)
            let storage = ModelStorage(rootDirectory: fallbackRoot)
            downloads = ModelDownloadController(
                manager: ModelDownloadManager(storage: storage, downloader: downloader),
                locator: DownloadedModelLocator(storage: storage)
            )
        }
        self.downloads = downloads

        BackgroundDownloadDelegate.onBackgroundEvents = { identifier, completion in
            guard identifier == BackgroundModelDownloader.sessionIdentifier else {
                completion()
                return
            }
            downloader.handleBackgroundEvents(completionHandler: completion)
        }

        // The runtime agent will construct MLXLLMService with this locator:
        // MLXLLMService(locator: downloads.locator)
        _ = downloads.locator
    }
}
