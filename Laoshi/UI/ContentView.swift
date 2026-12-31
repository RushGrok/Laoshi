import SwiftUI

struct ContentView: View {
    @Bindable var session: HomeSession

    var body: some View {
        NavigationStack {
            TutorView(session: session)
                .toolbar(.hidden, for: .navigationBar)
        }
    }
}

#Preview {
    ContentView(
        session: HomeSession(
            tutor: TutorEngine(llm: MockLLMService()),
            settings: AppSettings(defaults: UserDefaults(suiteName: "preview-content") ?? .standard)
        )
    )
}
