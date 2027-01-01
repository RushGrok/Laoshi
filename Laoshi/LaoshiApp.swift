import SwiftData
import SwiftUI

@main
struct LaoshiApp: App {
    @State private var session = AppSession()

    private let container: ModelContainer

    init() {
        container = LaoshiStore.makeAppContainer()
    }

    var body: some Scene {
        WindowGroup {
            ContentView(tutor: session.tutor, conversation: session.conversation)
        }
        .modelContainer(container)
    }
}

@MainActor
@Observable
final class AppSession {
    let tutor: TutorEngine
    let conversation: VoiceConversationSession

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
    }
}
