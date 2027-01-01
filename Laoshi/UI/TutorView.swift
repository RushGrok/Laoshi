import SwiftUI

struct TutorView: View {
    @Bindable var tutor: TutorEngine
    var conversation: VoiceConversationSession
    @Bindable var downloads: ModelDownloadController
    var runtime: LLMRuntimeController
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(TutorSettings.chineseVoiceKey) private var chineseVoiceRaw = ChineseVoice.mainland.rawValue
    #if DEBUG
    @AppStorage(TutorSettings.showGenerationMetricsKey) private var showGenerationMetrics = false
    #endif
    @State private var presentedSheet: TutorSheet?
    @State private var isBreathing = false
    @State private var draft = ""
    @FocusState private var inputFocused: Bool

    var body: some View {
        GeometryReader { geometry in
            let isPad = horizontalSizeClass == .regular
            let isLandscape = geometry.size.width > geometry.size.height

            ZStack(alignment: .topLeading) {
                backgroundGradient
                    .ignoresSafeArea()

                VStack(spacing: 12) {
                    header

                    if isPad && isLandscape {
                        landscapePadContent
                    } else {
                        stackedContent(isPad: isPad)
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, 12)

                #if DEBUG
                if showGenerationMetrics {
                    GenerationMetricsOverlay(
                        metrics: tutor.metrics,
                        isGenerating: tutor.isGenerating
                    )
                    .padding(.leading, 20)
                    .padding(.top, 10)
                }
                #endif
            }
        }
        .sheet(item: $presentedSheet) { sheet in
            switch sheet {
            case .settings:
                SettingsView(downloads: downloads)
            case .history:
                HistoryView()
            case .progress:
                ProgressStatsView()
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 2.6).repeatForever(autoreverses: true)) {
                isBreathing = true
            }
            conversation.chineseVoice = ChineseVoice(rawValue: chineseVoiceRaw) ?? .mainland
            Task {
                await downloads.prepareChosenModel()
                if downloads.isReadyForConversation {
                    await runtime.loadIfNeeded(requested: downloads.activeModel ?? downloads.chosenModel)
                    await conversation.start()
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                Task {
                    if !downloads.isReadyForConversation {
                        await downloads.prepareChosenModel()
                    }
                    if downloads.isReadyForConversation {
                        await runtime.loadIfNeeded(requested: downloads.activeModel ?? downloads.chosenModel)
                        await conversation.start()
                    }
                }
            case .background:
                conversation.pause()
                runtime.handleScenePhase(.background)
            default:
                runtime.handleScenePhase(.inactive)
            }
        }
        .onChange(of: chineseVoiceRaw) { _, raw in
            conversation.chineseVoice = ChineseVoice(rawValue: raw) ?? .mainland
        }
        .onChange(of: downloads.activeModel) { _, model in
            guard let model else { return }
            Task { await runtime.loadIfNeeded(requested: model) }
        }
        .onDisappear {
            conversation.pause()
        }
    }

    private var backgroundGradient: some View {
        LinearGradient(
            colors: [
                Color(red: 0.73, green: 0.87, blue: 0.97),
                Color(red: 0.86, green: 0.93, blue: 0.99),
                Color(red: 0.95, green: 0.97, blue: 1.00)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private var header: some View {
        HStack(spacing: 10) {
            Spacer()
            headerButton("clock.arrow.circlepath", label: "History") {
                presentedSheet = .history
            }
            headerButton("chart.bar.fill", label: "Progress") {
                presentedSheet = .progress
            }
            headerButton("gearshape.fill", label: "Settings") {
                presentedSheet = .settings
            }
        }
        .padding(.horizontal, 20)
        .zIndex(1)
    }

    private func stackedContent(isPad: Bool) -> some View {
        VStack(spacing: 10) {
            avatarCard(maxWidth: isPad ? 280 : 260, maxHeight: isPad ? 280 : 240)
                .padding(.horizontal, isPad ? 48 : 28)

            teacherName

            transcript(isPad: isPad)
                .frame(maxWidth: isPad ? 640 : .infinity)
                .padding(.horizontal, isPad ? 48 : 16)

            if !downloads.isReadyForConversation || downloads.isPreparing {
                ModelDownloadView(controller: downloads)
                    .padding(.horizontal, isPad ? 48 : 16)
            }

            composer
                .frame(maxWidth: isPad ? 640 : .infinity)
                .padding(.horizontal, isPad ? 48 : 16)
                .disabled(!downloads.isReadyForConversation)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var landscapePadContent: some View {
        HStack(alignment: .center, spacing: 28) {
            VStack(spacing: 12) {
                avatarCard(maxWidth: 320, maxHeight: 380)
                teacherName
            }
            .frame(maxWidth: 360)

            VStack(spacing: 10) {
                transcript(isPad: true)
                if !downloads.isReadyForConversation || downloads.isPreparing {
                    ModelDownloadView(controller: downloads)
                }
                composer
                    .disabled(!downloads.isReadyForConversation)
            }
            .frame(maxWidth: 520)
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func headerButton(_ systemName: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.title3)
                .foregroundStyle(Color(red: 0.22, green: 0.38, blue: 0.58))
                .padding(10)
                .background(.white.opacity(0.55), in: Circle())
        }
        .accessibilityLabel(label)
    }

    private var teacherName: some View {
        Text("Teacher Colton")
            .font(.title3.weight(.semibold))
            .foregroundStyle(Color(red: 0.16, green: 0.24, blue: 0.38))
    }

    private func avatarCard(maxWidth: CGFloat, maxHeight: CGFloat) -> some View {
        Image("TeacherColton")
            .resizable()
            .scaledToFill()
            .frame(maxWidth: maxWidth)
            .frame(maxHeight: maxHeight)
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .stroke(.white.opacity(0.7), lineWidth: 1)
            }
            .shadow(color: Color(red: 0.20, green: 0.38, blue: 0.58).opacity(0.22), radius: 18, y: 10)
            .scaleEffect(isBreathing ? 1.018 : 1.0)
            .clipped()
            .allowsHitTesting(false)
            .accessibilityLabel("Teacher Colton")
    }

    private func transcript(isPad: Bool) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(tutor.messages) { message in
                        ChatBubbleView(message: message)
                            .equatable()
                    }

                    if tutor.isGenerating {
                        LiveLaoshiBubbleView(
                            hanzi: tutor.liveHanzi,
                            pinyin: tutor.livePinyin,
                            english: tutor.liveEnglish,
                            correction: tutor.liveCorrection,
                            note: tutor.liveNote
                        )
                    }

                    if !conversation.lastHeard.isEmpty, conversation.phase == .learnerSpeaking {
                        ChatBubbleView(
                            message: ChatMessage(speaker: .learner, hanzi: conversation.lastHeard)
                        )
                    }

                    Color.clear
                        .frame(height: 1)
                        .id("transcript-bottom")
                }
                .padding(.vertical, 4)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: tutor.scrollTick) { _, _ in
                withAnimation(.easeOut(duration: 0.18)) {
                    proxy.scrollTo("transcript-bottom", anchor: .bottom)
                }
            }
            .onAppear {
                proxy.scrollTo("transcript-bottom", anchor: .bottom)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("transcript")
    }

    private var composer: some View {
        VStack(spacing: 8) {
            if let permissionMessage = conversation.permissionMessage {
                Text(permissionMessage)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if tutor.isGenerating {
                Button {
                    tutor.stopGeneration()
                } label: {
                    Label("Stop", systemImage: "stop.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(Color(red: 0.72, green: 0.24, blue: 0.24), in: Capsule())
                }
                .accessibilityLabel("Stop generating")
                .accessibilityIdentifier("stop-generating")
            }

            HStack(spacing: 10) {
                TextField("Type a message", text: $draft)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(.white.opacity(0.86), in: Capsule())
                    .focused($inputFocused)
                    .submitLabel(.send)
                    .onSubmit(sendDraft)
                    .disabled(tutor.isGenerating)
                    .accessibilityIdentifier("message-field")

                Button(action: sendDraft) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.title)
                        .foregroundStyle(
                            canSend
                                ? Color(red: 0.22, green: 0.45, blue: 0.72)
                                : Color(red: 0.22, green: 0.45, blue: 0.72).opacity(0.35)
                        )
                }
                .disabled(!canSend)
                .accessibilityLabel("Send")
                .accessibilityIdentifier("send-message")
            }
        }
    }

    private var canSend: Bool {
        !tutor.isGenerating && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func sendDraft() {
        let text = draft
        draft = ""
        inputFocused = false
        Task { await conversation.handleRecognizedUtterance(text) }
    }
}

private enum TutorSheet: String, Identifiable {
    case settings
    case history
    case progress

    var id: String { rawValue }
}

#Preview {
    let tutor = TutorEngine(llm: MockLLMService())
    TutorView(
        tutor: tutor,
        conversation: VoiceConversationSession(
            tutor: tutor,
            speakGreetingOnStart: false,
            usesLiveAudio: false
        ),
        downloads: PreviewModelDownload.controller,
        runtime: LLMRuntimeController(llm: MockLLMService())
    )
}
