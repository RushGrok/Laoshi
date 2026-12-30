import SwiftUI

struct TutorView: View {
    @State private var showSettings = false

    var body: some View {
        VStack(spacing: 20) {
            HStack {
                Spacer()
                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .padding(8)
                }
                .accessibilityLabel("Settings")
            }

            Spacer(minLength: 8)

            avatarPlaceholder

            Text("The tutor's words will appear here.")
                .font(.title3)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 24)

            Spacer(minLength: 8)

            Button(action: {}) {
                Image(systemName: "mic.fill")
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 84, height: 84)
                    .background(Circle().fill(Color.accentColor))
            }
            .accessibilityLabel("Microphone")
            .padding(.bottom, 12)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
    }

    private var avatarPlaceholder: some View {
        RoundedRectangle(cornerRadius: 36, style: .continuous)
            .fill(Color.accentColor.opacity(0.12))
            .overlay {
                VStack(spacing: 12) {
                    Image(systemName: "person.crop.circle")
                        .font(.system(size: 88))
                        .foregroundStyle(Color.accentColor)
                    Text("Laoshi")
                        .font(.title2.weight(.semibold))
                }
            }
            .frame(maxWidth: 280)
            .aspectRatio(3 / 4, contentMode: .fit)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Laoshi avatar placeholder")
    }
}

#Preview {
    TutorView()
}
