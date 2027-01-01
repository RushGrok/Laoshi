import SwiftUI

/// Spoken first-run flow: what Laoshi is, permissions, then the model download.
struct OnboardingView: View {
    @Bindable var downloads: ModelDownloadController
    var conversation: VoiceConversationSession
    var onFinished: () -> Void

    @State private var page = 0
    @State private var permissionMessage: String?
    @State private var isRequestingPermissions = false
    @State private var didSpeakWelcome = false
    private let speaker: any SpeechPlaying

    init(
        downloads: ModelDownloadController,
        conversation: VoiceConversationSession,
        speaker: any SpeechPlaying = TutorSpeechSynthesizer(),
        onFinished: @escaping () -> Void
    ) {
        self.downloads = downloads
        self.conversation = conversation
        self.speaker = speaker
        self.onFinished = onFinished
    }

    var body: some View {
        ZStack {
            backgroundGradient
                .ignoresSafeArea()

            VStack(spacing: 20) {
                HStack {
                    Spacer()
                    Button("Skip") {
                        finish()
                    }
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color(red: 0.22, green: 0.38, blue: 0.58))
                    .accessibilityIdentifier("onboarding-skip")
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)

                Image("TeacherColton")
                    .resizable()
                    .scaledToFill()
                    .frame(width: 168, height: 168)
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .stroke(.white.opacity(0.7), lineWidth: 1)
                    }
                    .accessibilityLabel("Teacher Colton")

                if page == 0 {
                    welcomePage
                } else {
                    setupPage
                }

                Spacer(minLength: 0)
            }
        }
        .task {
            await speakWelcomeIfNeeded()
        }
        .accessibilityIdentifier("onboarding")
    }

    private var welcomePage: some View {
        VStack(spacing: 16) {
            Text("Meet Teacher Colton")
                .font(.largeTitle.weight(.bold))
                .foregroundStyle(Color(red: 0.16, green: 0.24, blue: 0.38))
                .multilineTextAlignment(.center)

            Text("老师")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Color(red: 0.42, green: 0.28, blue: 0.16))

            Text("Laoshi is a Chinese teacher who lives on this device. Just talk. Teacher Colton listens, answers in simple Chinese, and helps you practice speaking. Nothing is sent to a server.")
                .font(.body)
                .foregroundStyle(Color(red: 0.22, green: 0.32, blue: 0.46))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)

            Button {
                page = 1
                Task { await speakSetup() }
            } label: {
                Text("Continue")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color(red: 0.22, green: 0.38, blue: 0.58))
            .padding(.horizontal, 32)
            .accessibilityIdentifier("onboarding-continue")
        }
    }

    private var setupPage: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Hear you, then get ready")
                .font(.title.weight(.bold))
                .foregroundStyle(Color(red: 0.16, green: 0.24, blue: 0.38))
                .frame(maxWidth: .infinity)

            Text("Laoshi needs the microphone and speech recognition so Teacher Colton can hear your Chinese. Both stay on this device.")
                .font(.body)
                .foregroundStyle(Color(red: 0.22, green: 0.32, blue: 0.46))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)

            Button {
                Task { await requestPermissions() }
            } label: {
                Text(isRequestingPermissions ? "Asking…" : "Allow microphone and speech")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color(red: 0.22, green: 0.38, blue: 0.58))
            .disabled(isRequestingPermissions)
            .accessibilityIdentifier("onboarding-permissions")

            if let permissionMessage {
                Text(permissionMessage)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }

            ModelDownloadView(controller: downloads)

            Button {
                finish()
            } label: {
                Text(downloads.isReadyForConversation ? "Start talking" : "Continue to Laoshi")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color(red: 0.28, green: 0.46, blue: 0.32))
            .accessibilityIdentifier("onboarding-start")
        }
        .padding(.horizontal, 24)
        .task {
            await downloads.prepareChosenModel()
        }
    }

    private var backgroundGradient: some View {
        LinearGradient(
            colors: [
                Color(red: 0.98, green: 0.90, blue: 0.76),
                Color(red: 0.99, green: 0.95, blue: 0.88),
                Color(red: 0.96, green: 0.97, blue: 1.00)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private func speakWelcomeIfNeeded() async {
        guard !didSpeakWelcome else { return }
        didSpeakWelcome = true
        await speaker.speak(
            [
                SpokenSegment(language: .chinese, text: "你好！我是你的中文老师。请跟我说话。"),
                SpokenSegment(
                    language: .english,
                    text: "Hi, I am Teacher Colton. Just talk to me, and I will help you practice Chinese."
                )
            ],
            chineseVoice: conversation.chineseVoice,
            rate: SpokenReplyPlanner.rate(for: .beginner)
        )
    }

    private func speakSetup() async {
        await speaker.speak(
            [
                SpokenSegment(
                    language: .english,
                    text: "I need the microphone so I can hear you. Then I will get the lesson ready."
                )
            ],
            chineseVoice: conversation.chineseVoice,
            rate: SpokenReplyPlanner.rate(for: .beginner)
        )
    }

    private func requestPermissions() async {
        isRequestingPermissions = true
        defer { isRequestingPermissions = false }
        if let error = await SpeechPermissions.request() {
            permissionMessage = error.errorDescription
        } else {
            permissionMessage = "Thank you. I can hear you now."
        }
    }

    private func finish() {
        speaker.stopSpeaking()
        onFinished()
    }
}
