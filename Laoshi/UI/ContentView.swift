import SwiftUI

struct ContentView: View {
    @Bindable var tutor: TutorEngine

    var body: some View {
        NavigationStack {
            TutorView(tutor: tutor)
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: RuntimeTestRoute.self) { _ in
                    RuntimeTestView()
                }
        }
    }
}

enum RuntimeTestRoute: Hashable {
    case runtimeTest
}

#Preview {
    ContentView(tutor: TutorEngine(llm: MockLLMService()))
}
