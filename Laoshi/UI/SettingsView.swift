import SwiftUI

enum TutorSettings {
    static let showGenerationMetricsKey = "showGenerationMetrics"
}

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(TutorSettings.showGenerationMetricsKey) private var showGenerationMetrics = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Show generation metrics", isOn: $showGenerationMetrics)
                } header: {
                    Text("Debug")
                } footer: {
                    Text("Shows time to first token and tokens per second while Laoshi replies.")
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }
}

#Preview {
    SettingsView()
}
