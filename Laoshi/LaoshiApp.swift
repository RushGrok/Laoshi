import SwiftData
import SwiftUI

@main
struct LaoshiApp: App {
    @State private var session = AppSession()

    var body: some Scene {
        WindowGroup {
            ContentView(tutor: session.tutor, conversation: session.conversation)
        }
        .modelContainer(for: [KnownWord.self, Mistake.self])
    }
}

@MainActor
@Observable
final class AppSession {
    let tutor: TutorEngine
    let conversation: ConversationSession

    init() {
        let tutor = TutorEngine(
            llm: MockLLMService(),
            attention: MockAttentionService(),
            restorePersistedLevel: true
        )
        self.tutor = tutor
        let runningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        self.conversation = ConversationSession(
            tutor: tutor,
            speakGreetingOnStart: !runningTests,
            usesLiveAudio: !runningTests
        )
    }
}
