import SwiftUI

struct SettingsView: View {
    @Bindable var session: HomeSession
    @Bindable var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @State private var confirmOffload = false

    init(session: HomeSession) {
        self.session = session
        self.settings = session.settings
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Model") {
                    ForEach(ModelChoice.allCases) { model in
                        Button {
                            Task { await session.selectModel(model) }
                        } label: {
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(model.displayName)
                                        .foregroundStyle(.primary)
                                    Text("\(model.sizeDescription) · \(model.huggingFaceID)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    if let note = model.memoryNote {
                                        Text(note)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if settings.selectedModel == model {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(Color(red: 0.22, green: 0.38, blue: 0.58))
                                }
                            }
                        }
                    }

                    Toggle("Keep other downloaded models", isOn: Binding(
                        get: { settings.keepOtherModels },
                        set: { newValue in
                            Task { await session.setKeepOtherModels(newValue) }
                        }
                    ))
                    Text("When this is off, only the selected model stays on the phone.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Storage") {
                    LabeledContent("Models on this phone", value: ByteCountFormat.string(from: session.totalModelBytes))
                    ForEach(session.installedModels) { info in
                        LabeledContent(info.model.shortName, value: ByteCountFormat.string(from: info.byteCount))
                    }
                    Button("Offload selected model", role: .destructive) {
                        confirmOffload = true
                    }
                    .disabled(session.totalModelBytes == 0)
                    Text("Offloading deletes the downloaded weights. You can download them again later.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Voice") {
                    Picker("Listen in", selection: $settings.listenLanguage) {
                        ForEach(SpeechLanguage.allCases) { language in
                            Text(language.accessibilityName).tag(language)
                        }
                    }
                    VStack(alignment: .leading) {
                        Text("Speaking speed")
                        Slider(
                            value: Binding(
                                get: { Double(settings.speechRate) },
                                set: { session.applySpeechRate(Float($0)) }
                            ),
                            in: 0.30...0.55
                        )
                        Text(settings.speechRate < 0.4 ? "Slower, easier for learners" : "Closer to a normal speaking speed")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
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
            .confirmationDialog(
                "Delete the downloaded model?",
                isPresented: $confirmOffload,
                titleVisibility: .visible
            ) {
                Button("Offload \(ByteCountFormat.string(from: session.totalModelBytes))", role: .destructive) {
                    Task { await session.offloadSelectedModel() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This frees space on the phone. Teacher Colton will need to download the model again before answering.")
            }
        }
    }
}

#Preview {
    SettingsView(
        session: HomeSession(
            tutor: TutorEngine(llm: MockLLMService()),
            settings: AppSettings(defaults: UserDefaults(suiteName: "preview-settings") ?? .standard)
        )
    )
}
