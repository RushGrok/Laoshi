import SwiftUI

enum TutorSettings {
    static let showGenerationMetricsKey = "showGenerationMetrics"
    static let chineseVoiceKey = "chineseVoice"
}

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(TutorSettings.showGenerationMetricsKey) private var showGenerationMetrics = false
    @AppStorage(TutorSettings.chineseVoiceKey) private var chineseVoiceRaw = ChineseVoice.mainland.rawValue

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Chinese voice", selection: $chineseVoiceRaw) {
                        Text("China mainland (zh-CN)").tag(ChineseVoice.mainland.rawValue)
                        Text("Taiwan (zh-TW)").tag(ChineseVoice.taiwan.rawValue)
                    }
                    LabeledContent("Installed voice") {
                        Text(VoiceCatalog.qualityLabel(language: chineseVoiceRaw))
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Speech")
                } footer: {
                    Text("Laoshi listens while the app is open and speaks replies on this device. Recognition stays on-device and does not use the network.")
                }

                Section {
                    Text(VoiceDownloadGuide.instructions)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Better Chinese voice")
                } footer: {
                    Text("On iOS 18 the menu is Spoken Content. On iOS 26 it is Read & Speak. Download Enhanced or Premium, then reopen Laoshi.")
                }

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
