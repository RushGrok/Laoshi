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
        do {
            container = try LaoshiStore.makeContainer()
        } catch {
            fatalError("Could not open the on-device Laoshi store: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView(tutor: tutor)
        }
        .modelContainer(container)
    }
}
