import SwiftData
import SwiftUI

struct ContentView: View {
    @Bindable var tutor: TutorEngine
    var conversation: VoiceConversationSession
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
        conversation: VoiceConversationSession(
            tutor: tutor,
            speakGreetingOnStart: false,
            usesLiveAudio: false
        )
    )
    .modelContainer(for: LaoshiSchemaV2.models, inMemory: true)
}
