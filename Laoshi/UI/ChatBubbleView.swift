import SwiftUI

struct ChatBubbleView: View, Equatable {
    let message: ChatMessage

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            if message.speaker == .learner {
                Spacer(minLength: 48)
            }

            bubble
                .frame(maxWidth: 420, alignment: message.speaker == .learner ? .trailing : .leading)

            if message.speaker == .laoshi {
                Spacer(minLength: 48)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var bubble: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(message.hanzi)
                .font(.title3.weight(.semibold))
                .foregroundStyle(hanziColor)
                .fixedSize(horizontal: false, vertical: true)

            if message.speaker == .laoshi {
                if !message.pinyin.isEmpty {
                    Text(message.pinyin)
                        .font(.subheadline)
                        .foregroundStyle(Color(red: 0.28, green: 0.40, blue: 0.56))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !message.english.isEmpty {
                    Text(message.english)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !message.correction.isEmpty {
                    Text("Try: \(message.correction)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color(red: 0.28, green: 0.40, blue: 0.56))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !message.note.isEmpty {
                    Text(message.note)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(background, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(.white.opacity(0.9), lineWidth: 1)
        }
        .shadow(color: Color.black.opacity(0.06), radius: 8, y: 3)
    }

    private var hanziColor: Color {
        message.speaker == .learner
            ? Color.white
            : Color(red: 0.14, green: 0.22, blue: 0.34)
    }

    private var background: Color {
        message.speaker == .learner
            ? Color(red: 0.22, green: 0.45, blue: 0.72)
            : Color.white.opacity(0.82)
    }
}

/// Isolated live bubble so completed rows stay unchanged while tokens arrive.
struct LiveLaoshiBubbleView: View {
    let hanzi: String
    let pinyin: String
    let english: String
    var correction: String = ""
    var note: String = ""

    var body: some View {
        ChatBubbleView(
            message: ChatMessage(
                speaker: .laoshi,
                hanzi: hanzi.isEmpty ? "…" : hanzi,
                pinyin: pinyin,
                english: english,
                correction: correction,
                note: note
            )
        )
    }
}
