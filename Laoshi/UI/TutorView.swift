import SwiftUI

struct TutorView: View {
    @Bindable var tutor: TutorEngine
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var showSettings = false
    @State private var isBreathing = false

    var body: some View {
        GeometryReader { geometry in
            let isPad = horizontalSizeClass == .regular
            let isLandscape = geometry.size.width > geometry.size.height

            ZStack {
                backgroundGradient
                    .ignoresSafeArea()

                VStack(spacing: 16) {
                    header

                    if isPad && isLandscape {
                        landscapePadContent
                    } else {
                        stackedContent(isPad: isPad)
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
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

    private func stackedContent(isPad: Bool) -> some View {
        VStack(spacing: 16) {
            Spacer(minLength: isPad ? 12 : 4)

            avatarCard(maxWidth: isPad ? 420 : .infinity, maxHeight: isPad ? 520 : 480)
                .padding(.horizontal, isPad ? 48 : 28)

            teacherName

            captionBubble
                .frame(maxWidth: isPad ? 520 : .infinity)
                .padding(.horizontal, isPad ? 48 : 24)

            runtimeTestLink

            Spacer(minLength: 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var landscapePadContent: some View {
        HStack(alignment: .center, spacing: 36) {
            VStack(spacing: 16) {
                avatarCard(maxWidth: 380, maxHeight: 460)
                teacherName
            }
            .frame(maxWidth: 420)

            VStack(spacing: 16) {
                captionBubble
                    .frame(maxWidth: 460)
                runtimeTestLink
            }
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
        Image("TeacherColton")
            .resizable()
            .scaledToFill()
            .frame(maxWidth: maxWidth)
            .frame(maxHeight: maxHeight)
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

    private var runtimeTestLink: some View {
        NavigationLink(value: RuntimeTestRoute.runtimeTest) {
            Text("Runtime test")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color(red: 0.22, green: 0.38, blue: 0.58))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.white.opacity(0.7), in: Capsule())
        }
        .accessibilityHint("Download the tiny Qwen model and time Teacher Colton on this device")
    }
}

#Preview {
    TutorView(tutor: TutorEngine(llm: MockLLMService()))
}
