import SwiftData
import SwiftUI

/// Secondary history list. Voice conversation stays the primary surface.
struct HistoryView: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \ConversationSession.startedAt, order: .reverse)
    private var sessions: [ConversationSession]

    var body: some View {
        NavigationStack {
            Group {
                if sessions.isEmpty {
                    ContentUnavailableView(
                        "No conversations yet",
                        systemImage: "text.bubble",
                        description: Text("Talk with Laoshi and the turns will show up here.")
                    )
                } else {
                    List(sessions) { session in
                        NavigationLink {
                            SessionDetailView(session: session)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(session.title.isEmpty ? "Practice" : session.title)
                                    .font(.headline)
                                Text(session.startedAt.formatted(date: .abbreviated, time: .shortened))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                Text("\(session.turns.count) turns")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("History")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

private struct SessionDetailView: View {
    let session: ConversationSession

    var body: some View {
        List(session.turns.sorted { $0.date < $1.date }) { turn in
            VStack(alignment: .leading, spacing: 4) {
                Text(turn.speaker == .learner ? "You" : "Laoshi")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(turn.hanzi)
                    .font(.title3)
                if !turn.english.isEmpty {
                    Text(turn.english)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if turn.speaker == .learner, !turn.learnerText.isEmpty, turn.learnerText != turn.hanzi {
                    Text(turn.learnerText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        }
        .navigationTitle(session.startedAt.formatted(date: .abbreviated, time: .shortened))
    }
}

#Preview {
    HistoryView()
        .modelContainer(for: LaoshiSchemaV2.models, inMemory: true)
}
