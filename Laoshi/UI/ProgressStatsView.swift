import SwiftData
import SwiftUI

/// Simple progress screen: words known, due today, streak, recurring mistakes.
struct ProgressStatsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var snapshot = LearnerProgressSnapshot.empty

    var body: some View {
        NavigationStack {
            List {
                Section("Today") {
                    LabeledContent("Words known", value: "\(snapshot.wordsKnown)")
                    LabeledContent("Due today", value: "\(snapshot.dueToday)")
                    LabeledContent("Streak", value: "\(snapshot.streak) day\(snapshot.streak == 1 ? "" : "s")")
                    LabeledContent("Longest streak", value: "\(snapshot.longestStreak)")
                }

                Section("Recurring mistakes") {
                    if snapshot.topMistakes.isEmpty {
                        Text("None open right now.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(snapshot.topMistakes.enumerated()), id: \.offset) { _, mistake in
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(mistake.text) → \(mistake.correction)")
                                Text("Seen \(mistake.repeatCount)× · \(mistake.pattern)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section("Tone stats") {
                    if snapshot.toneStats.isEmpty {
                        Text("Sprint 8 will fill per-tone and tone-pair errors.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(snapshot.toneStats, id: \.key) { stat in
                            LabeledContent(stat.key, value: "\(stat.errorCount)/\(stat.attemptCount)")
                        }
                    }
                }
            }
            .navigationTitle("Progress")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear(perform: reload)
        }
    }

    private func reload() {
        snapshot = (try? LearnerProgress.snapshot(in: modelContext)) ?? .empty
    }
}

#Preview {
    ProgressStatsView()
        .modelContainer(for: LaoshiSchemaV2.models, inMemory: true)
}
