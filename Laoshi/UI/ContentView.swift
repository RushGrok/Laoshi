import SwiftUI

struct ContentView: View {
    @Bindable var tutor: TutorEngine

    var body: some View {
        NavigationStack {
            TutorView(tutor: tutor)
                .toolbar(.hidden, for: .navigationBar)
        }
    }
}

#Preview {
    ContentView(tutor: TutorEngine(llm: MockLLMService()))
}
