import SwiftData
import SwiftUI

struct ContentView: View {
    @Bindable var tutor: TutorEngine
    var conversation: VoiceConversationSession
    @Bindable var downloads: ModelDownloadController
    var runtime: LLMRuntimeController
    @Binding var onboarding: OnboardingStore
    @Environment(\.modelContext) private var modelContext
    @State private var showOnboarding: Bool

    init(
        tutor: TutorEngine,
        conversation: VoiceConversationSession,
        downloads: ModelDownloadController,
        runtime: LLMRuntimeController,
        onboarding: Binding<OnboardingStore>
    ) {
        self.tutor = tutor
        self.conversation = conversation
        self.downloads = downloads
        self.runtime = runtime
        self._onboarding = onboarding
        self._showOnboarding = State(initialValue: onboarding.wrappedValue.shouldShow)
    }

    var body: some View {
        NavigationStack {
            Group {
                if showOnboarding {
                    OnboardingView(
                        downloads: downloads,
                        conversation: conversation
                    ) {
                        onboarding.markCompleted()
                        showOnboarding = false
                    }
                } else {
                    TutorView(
                        tutor: tutor,
                        conversation: conversation,
                        downloads: downloads,
                        runtime: runtime
                    )
                }
            }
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
        ),
        downloads: PreviewModelDownload.controller,
        runtime: LLMRuntimeController(llm: MockLLMService()),
        onboarding: .constant(OnboardingStore(arguments: ["-skipOnboarding"], isRunningTests: true))
    )
    .modelContainer(for: LaoshiSchemaV2.models, inMemory: true)
}
