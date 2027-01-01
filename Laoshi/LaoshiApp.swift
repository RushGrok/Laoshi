import SwiftData
import SwiftUI

@main
struct LaoshiApp: App {
    @State private var tutor = TutorEngine(
        llm: MockLLMService(),
        attention: MockAttentionService(),
        restorePersistedLevel: true
    )

    var body: some Scene {
        WindowGroup {
            ContentView(tutor: tutor)
        }
        .modelContainer(for: [KnownWord.self, Mistake.self])
    }
}
