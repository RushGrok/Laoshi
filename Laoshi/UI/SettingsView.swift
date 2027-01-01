import SwiftUI

enum TutorSettings {
    static let showGenerationMetricsKey = "showGenerationMetrics"
    static let chineseVoiceKey = "chineseVoice"
    static let useMLXRuntimeKey = LLMRuntimeAvailability.useMLXDefaultsKey
}

struct SettingsView: View {
    @Bindable var downloads: ModelDownloadController
    @Environment(\.dismiss) private var dismiss
    @AppStorage(TutorSettings.chineseVoiceKey) private var chineseVoiceRaw = ChineseVoice.mainland.rawValue
    #if DEBUG
    @AppStorage(TutorSettings.showGenerationMetricsKey) private var showGenerationMetrics = false
    @AppStorage(TutorSettings.useMLXRuntimeKey) private var useMLXRuntime = true
    #endif
    @State private var pendingDelete: ModelChoice?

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
                    LabeledContent("Chosen model", value: downloads.chosenModel.shortName)
                    LabeledContent("Active model", value: downloads.activeModel?.shortName ?? "None")
                    if downloads.activeModel != downloads.chosenModel {
                        Text("The active model can differ from the chosen model when the runtime falls back to a smaller model that is already on this device.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(ModelChoice.allCases, id: \.self) { choice in
                        VStack(alignment: .leading, spacing: 6) {
                            Button {
                                Task { await downloads.choose(choice) }
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(choice.displayName)
                                            .foregroundStyle(.primary)
                                        Text("\(choice.sizeDescription) · \(downloads.state(for: choice).rawValue)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if downloads.chosenModel == choice {
                                        Image(systemName: "checkmark.circle.fill")
                                    }
                                }
                            }
                            if downloads.state(for: choice) == .ready {
                                Button("Delete \(choice.shortName)", role: .destructive) {
                                    pendingDelete = choice
                                }
                                .font(.caption)
                            }
                        }
                    }
                    if downloads.recommendsSmallModel {
                        Text("This device has about 4 GB of memory. 0.5B is the smaller, faster choice.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Model")
                } footer: {
                    Text("Switching to a model that is already downloaded does not use the network. Deleting a model frees its space.")
                }

                #if DEBUG
                Section {
                    Toggle("Show generation metrics", isOn: $showGenerationMetrics)
                    Toggle("Use on-device MLX model", isOn: $useMLXRuntime)
                        .disabled(!LLMRuntimeAvailability.isMLXSupported)
                } header: {
                    Text("Debug")
                } footer: {
                    Text(runtimeFooter)
                }
                #endif
            }
            .navigationTitle("Settings")
            .confirmationDialog(
                "Delete this model?",
                isPresented: Binding(
                    get: { pendingDelete != nil },
                    set: { if !$0 { pendingDelete = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Delete", role: .destructive) {
                    if let pendingDelete {
                        Task { await downloads.delete(pendingDelete) }
                    }
                    pendingDelete = nil
                }
                Button("Cancel", role: .cancel) {
                    pendingDelete = nil
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }

    #if DEBUG
    private var runtimeFooter: String {
        if LLMRuntimeAvailability.isMLXSupported {
            return "Shows time to first token, tokens per second, and peak memory. Turn MLX off to use the mock replies. Restart Laoshi after changing the runtime."
        }
        return "The simulator always uses mock replies. MLX needs a real iPhone or iPad GPU. Metrics still show mock timing."
    }
    #endif
}

#Preview {
    SettingsView(downloads: PreviewModelDownload.controller)
}
