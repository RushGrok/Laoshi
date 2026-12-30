import SwiftUI

struct TutorView: View {
    @Bindable var tutor: TutorEngine
    @State private var showSettings = false
    @State private var isBreathing = false

    var body: some View {
        ZStack {
            backgroundGradient
                .ignoresSafeArea()

            VStack(spacing: 16) {
                header

                avatarCard
                    .padding(.horizontal, 28)

                Text("Teacher Colton")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Color(red: 0.16, green: 0.24, blue: 0.38))

                captionBubble
                    .padding(.horizontal, 24)

                Spacer(minLength: 8)

                micButton
                    .padding(.bottom, 18)
            }
            .padding(.top, 8)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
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

    private var avatarCard: some View {
        Image("TeacherColton")
            .resizable()
            .scaledToFill()
            .frame(maxWidth: .infinity)
            .frame(maxHeight: 460)
            .clipShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 36, style: .continuous)
                    .stroke(.white.opacity(0.7), lineWidth: 1)
            }
            .shadow(color: Color(red: 0.20, green: 0.38, blue: 0.58).opacity(0.22), radius: 18, y: 10)
            .scaleEffect(isBreathing ? 1.018 : 1.0)
            .accessibilityLabel("Teacher Colton")
    }

    private var captionBubble: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(tutor.hanzi)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Color(red: 0.14, green: 0.22, blue: 0.34))
            Text(tutor.pinyin)
                .font(.subheadline)
                .foregroundStyle(Color(red: 0.28, green: 0.40, blue: 0.56))
            Text(tutor.english)
                .font(.subheadline)
                .foregroundStyle(.secondary)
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
        .accessibilityElement(children: .combine)
    }

    private var micButton: some View {
        Button(action: {}) {
            Image(systemName: "mic.fill")
                .font(.system(size: 32, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 88, height: 88)
                .background(
                    Circle()
                        .fill(Color.accentColor)
                        .shadow(color: Color.accentColor.opacity(0.35), radius: 12, y: 6)
                )
        }
        .accessibilityLabel("Microphone")
    }
}

#Preview {
    TutorView(tutor: TutorEngine(llm: MockLLMService()))
}
