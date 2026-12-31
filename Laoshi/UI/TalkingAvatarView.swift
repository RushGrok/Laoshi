import SwiftUI

struct TalkingAvatarView: View {
    var isSpeaking: Bool
    var isBreathing: Bool
    var maxWidth: CGFloat
    var maxHeight: CGFloat

    var body: some View {
        TimelineView(.animation(minimumInterval: isSpeaking ? 0.08 : 1, paused: !isSpeaking)) { timeline in
            let mouthOpen = mouthOpenAmount(at: timeline.date)
            Image("TeacherColton")
                .resizable()
                .scaledToFill()
                .frame(maxWidth: maxWidth)
                .frame(maxHeight: maxHeight)
                .overlay {
                    GeometryReader { geometry in
                        if isSpeaking {
                            talkingMouth(in: geometry.size, open: mouthOpen)
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 36, style: .continuous)
                        .stroke(.white.opacity(0.7), lineWidth: 1)
                }
                .shadow(color: Color(red: 0.20, green: 0.38, blue: 0.58).opacity(0.22), radius: 18, y: 10)
                .scaleEffect(isBreathing ? 1.018 : 1.0)
                .accessibilityLabel(isSpeaking ? "Teacher Colton is speaking" : "Teacher Colton")
        }
    }

    private func mouthOpenAmount(at date: Date) -> CGFloat {
        let cycle = date.timeIntervalSinceReferenceDate * 9
        return 0.35 + 0.65 * abs(sin(cycle))
    }

    private func talkingMouth(in size: CGSize, open: CGFloat) -> some View {
        let width = size.width * 0.16
        let height = size.height * (0.018 + 0.028 * open)
        return Ellipse()
            .fill(Color(red: 0.45, green: 0.18, blue: 0.20))
            .overlay {
                Ellipse()
                    .fill(Color(red: 0.86, green: 0.42, blue: 0.42).opacity(0.85))
                    .padding(.horizontal, width * 0.22)
                    .padding(.vertical, height * 0.28)
                    .opacity(open)
            }
            .frame(width: width, height: height)
            .position(x: size.width * 0.50, y: size.height * 0.455)
            .allowsHitTesting(false)
    }
}
