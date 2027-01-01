import SwiftData
import SwiftUI

struct ContentView: View {
    @Bindable var tutor: TutorEngine
    var conversation: ConversationSession
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        NavigationStack {
            TutorView(tutor: tutor, conversation: conversation)
                .toolbar(.hidden, for: .navigationBar)
        }
        .onAppear {
            tutor.attach(modelContext: modelContext)
        }
    }
}

#Preview {
    let tutor = TutorEngine(llm: MockLLMService())
    ContentView(
        tutor: tutor,
        conversation: ConversationSession(
            tutor: tutor,
            speakGreetingOnStart: false,
            usesLiveAudio: false
        )
    )
}
