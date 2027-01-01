import SwiftData
import SwiftUI

@main
struct LaoshiApp: App {
    @State private var tutor = TutorEngine(
        llm: MockLLMService(),
        attention: MockAttentionService(),
        restorePersistedLevel: true
    )

    private let container: ModelContainer

    init() {
        container = LaoshiStore.makeAppContainer()
    }

    var body: some Scene {
        WindowGroup {
            ContentView(tutor: tutor)
        }
        .modelContainer(container)
    }
}
