import SwiftUI

struct TutorView: View {
    @Bindable var session: HomeSession
    @Bindable var settings: AppSettings
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var showSettings = false
    @State private var isBreathing = false
    @State private var typedQuestion = ""
    @State private var micPressed = false

    init(session: HomeSession) {
        self.session = session
        self.settings = session.settings
    }

    var body: some View {
        GeometryReader { geometry in
            let isPad = horizontalSizeClass == .regular
            let isLandscape = geometry.size.width > geometry.size.height

            ZStack {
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
                .padding(.bottom, 16)
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView(session: session)
        }
        .task {
            await session.start()
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 2.6).repeatForever(autoreverses: true)) {
                isBreathing = true
            }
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
        HStack {
            Spacer()
            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.title3)
                    .foregroundStyle(Color(red: 0.22, green: 0.38, blue: 0.58))
                    .padding(10)
                    .background(.white.opacity(0.55), in: Circle())
            }
            .accessibilityLabel("Settings")
        }
        .padding(.horizontal, 20)
    }

    private func stackedContent(isPad: Bool) -> some View {
        ScrollView {
            VStack(spacing: 10) {
                avatarCard(maxWidth: isPad ? 420 : .infinity, maxHeight: isPad ? 420 : 240)
                    .padding(.horizontal, isPad ? 48 : 28)

                teacherName
                captionBubble
                    .padding(.horizontal, isPad ? 48 : 24)

                conversationControls
                    .padding(.horizontal, isPad ? 48 : 24)
            }
            .padding(.bottom, 12)
        }
    }

    private var landscapePadContent: some View {
        HStack(alignment: .center, spacing: 36) {
            VStack(spacing: 16) {
                avatarCard(maxWidth: 380, maxHeight: 420)
                teacherName
            }
            .frame(maxWidth: 420)

            ScrollView {
                VStack(spacing: 16) {
                    captionBubble
                    conversationControls
                }
            }
            .frame(maxWidth: 460)
        }
        .padding(.horizontal, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var teacherName: some View {
        Text("Teacher Colton")
            .font(.title2.weight(.semibold))
            .foregroundStyle(Color(red: 0.16, green: 0.24, blue: 0.38))
    }

    private func avatarCard(maxWidth: CGFloat, maxHeight: CGFloat) -> some View {
        TalkingAvatarView(
            isSpeaking: session.isSpeaking,
            isBreathing: isBreathing,
            maxWidth: maxWidth,
            maxHeight: maxHeight
        )
    }

    private var captionBubble: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(session.tutor.hanzi)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Color(red: 0.14, green: 0.22, blue: 0.34))
            if !session.tutor.pinyin.isEmpty {
                Text(session.tutor.pinyin)
                    .font(.subheadline)
                    .foregroundStyle(Color(red: 0.28, green: 0.40, blue: 0.56))
            }
            if !session.tutor.english.isEmpty {
                Text(session.tutor.english)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if session.phase == .ready, !session.lastAnswerRaw.isEmpty {
                HStack {
                    Button {
                        session.speakLastAnswer()
                    } label: {
                        Label("Replay", systemImage: "speaker.wave.2.fill")
                    }
                    .buttonStyle(.bordered)
                    .tint(Color(red: 0.22, green: 0.38, blue: 0.58))

                    if session.isSpeaking {
                        Button("Stop") {
                            session.stopSpeaking()
                        }
                        .buttonStyle(.bordered)
                    }
                    Spacer()
                }
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(.white.opacity(0.78), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(.white.opacity(0.9), lineWidth: 1)
        }
        .shadow(color: Color.black.opacity(0.06), radius: 10, y: 4)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var conversationControls: some View {
        if session.phase != .ready {
            ModelDownloadView(session: session)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                if !LLMRuntimeAvailability.isSupported {
                    Text(LLMRuntimeAvailability.unsupportedMessage)
                        .font(.footnote)
                        .foregroundStyle(Color(red: 0.28, green: 0.40, blue: 0.56))
                }

                Picker("Listen in", selection: $settings.listenLanguage) {
                    ForEach(SpeechLanguage.allCases) { language in
                        Text(language.displayName).tag(language)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityLabel("Speech language")

                if !session.recognizedText.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("You said")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color(red: 0.28, green: 0.40, blue: 0.56))
                        Text(session.recognizedText)
                            .font(.body)
                            .foregroundStyle(Color(red: 0.14, green: 0.22, blue: 0.34))
                        HStack {
                            Button("Ask Teacher Colton") {
                                Task { await session.sendRecognizedText() }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Color(red: 0.22, green: 0.38, blue: 0.58))
                            .disabled(session.isGenerating || session.isListening)

                            Button("Clear") {
                                session.recognizedText = ""
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white.opacity(0.78), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }

                micButton

                if let errorMessage = session.errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                HStack {
                    Text("Speed")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Slider(
                        value: Binding(
                            get: { Double(settings.speechRate) },
                            set: { session.applySpeechRate(Float($0)) }
                        ),
                        in: 0.30...0.55
                    )
                    Text(settings.speechRate < 0.4 ? "Slow" : "Normal")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 52, alignment: .trailing)
                }

                HStack {
                    TextField("Or type a question", text: $typedQuestion)
                        .textFieldStyle(.roundedBorder)
                    Button("Ask") {
                        let question = typedQuestion
                        typedQuestion = ""
                        Task { await session.ask(question) }
                    }
                    .disabled(typedQuestion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || session.isGenerating)
                }

                if session.isGenerating {
                    ProgressView("Teacher Colton is answering…")
                }

                if let metrics = session.metrics {
                    Text("Load \(formatSeconds(metrics.loadTime)) · first token \(formatSeconds(metrics.timeToFirstToken)) · \(metrics.tokensGenerated) tokens · \(String(format: "%.1f", metrics.tokensPerSecond)) tok/s")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                if session.errorMessage == nil, !session.statusText.isEmpty {
                    Text(session.statusText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var micButton: some View {
        VStack(spacing: 8) {
            Image(systemName: session.isListening ? "mic.fill" : "mic")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 76, height: 76)
                .background(
                    session.isListening
                        ? Color(red: 0.78, green: 0.24, blue: 0.28)
                        : Color(red: 0.22, green: 0.38, blue: 0.58),
                    in: Circle()
                )
                .shadow(color: Color.black.opacity(0.12), radius: 8, y: 4)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { _ in
                            guard !micPressed, !session.isGenerating else { return }
                            micPressed = true
                            Task { await session.beginTalking() }
                        }
                        .onEnded { _ in
                            micPressed = false
                            Task { await session.endTalking() }
                        }
                )
                .accessibilityLabel("Push to talk")
                .accessibilityHint("Hold to speak, then release. The recognized text appears before it is sent.")
                .accessibilityAddTraits(.isButton)

            Text(session.isListening ? "Listening… release to stop" : "Hold to talk")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color(red: 0.22, green: 0.38, blue: 0.58))
        }
        .frame(maxWidth: .infinity)
    }

    private func formatSeconds(_ value: TimeInterval) -> String {
        String(format: "%.2f s", value)
    }
}

#Preview {
    TutorView(
        session: HomeSession(
            tutor: TutorEngine(llm: MockLLMService()),
            settings: AppSettings(defaults: UserDefaults(suiteName: "preview") ?? .standard)
        )
    )
}
