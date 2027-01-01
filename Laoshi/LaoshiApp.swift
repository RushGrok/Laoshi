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
                downloads: session.downloads,
                runtime: session.runtime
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
    let runtime: LLMRuntimeController
    private let backgroundDownloader: BackgroundModelDownloader

    init() {
        let storage: ModelStorage
        if let applicationStorage = try? ModelStorage.applicationSupport() {
            storage = applicationStorage
        } else {
            let fallbackRoot = FileManager.default.temporaryDirectory.appending(path: "LaoshiModels", directoryHint: .isDirectory)
            storage = ModelStorage(rootDirectory: fallbackRoot)
        }
        let downloader = BackgroundModelDownloader(storage: storage)
        self.backgroundDownloader = downloader
        let manager = ModelDownloadManager(storage: storage, downloader: downloader)
        let locator = DownloadedModelLocator(storage: storage)
        let downloads = ModelDownloadController(manager: manager, locator: locator)
        self.downloads = downloads

        BackgroundDownloadDelegate.onBackgroundEvents = { identifier, completion in
            guard identifier == BackgroundModelDownloader.sessionIdentifier else {
                completion()
                return
            }
            downloader.handleBackgroundEvents(completionHandler: completion)
        }

        let llm = LLMServiceFactory.make(locator: locator)
        let tutor = TutorEngine(
            llm: llm,
            attention: MockAttentionService(),
            model: downloads.chosenModel,
            restorePersistedLevel: true
        )
        self.tutor = tutor
        let runtime = LLMRuntimeController(llm: llm)
        runtime.attach(tutor: tutor)
        self.runtime = runtime
        tutor.ensureModelLoaded = { [weak runtime, weak downloads, weak tutor] in
            let requested = downloads?.activeModel ?? tutor?.model
            await runtime?.loadIfNeeded(requested: requested)
        }
        let runningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        self.conversation = VoiceConversationSession(
            tutor: tutor,
            speakGreetingOnStart: !runningTests,
            usesLiveAudio: !runningTests
        )
        if !runningTests {
            runtime.start()
        }
    }
}
