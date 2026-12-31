import SwiftData
import SwiftUI

@main
struct LaoshiApp: App {
    @State private var settings = AppSettings()
    @State private var session: HomeSession

    init() {
        let settings = AppSettings()
        let tutor = TutorEngine(
            llm: MockLLMService(),
            attention: MockAttentionService()
        )
        _settings = State(initialValue: settings)
        _session = State(initialValue: HomeSession(tutor: tutor, settings: settings))
    }

    var body: some Scene {
        WindowGroup {
            ContentView(session: session)
        }
        .modelContainer(for: [KnownWord.self, Mistake.self])
    }
}
