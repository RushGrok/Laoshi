import SwiftUI

struct ContentView: View {
    @Bindable var tutor: TutorEngine
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        NavigationStack {
            TutorView(tutor: tutor)
                .toolbar(.hidden, for: .navigationBar)
        }
        .onAppear {
            tutor.attach(modelContext: modelContext)
        }
    }
}

#Preview {
    ContentView(tutor: TutorEngine(llm: MockLLMService()))
        .modelContainer(for: LaoshiSchemaV2.models, inMemory: true)
}
