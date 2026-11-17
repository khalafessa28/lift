import SwiftUI

/// The AI meal assistant: on/off, a key for each provider, the model each one uses, which one logs meals,
/// web search and a side-by-side comparison (SPEC §18.3).
struct AISettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var testing = false
    @State private var testResult: String?

    var body: some View {
        @Bindable var profile = model.profile
        let keyed = AIProvider.allCases.filter(model.hasAIKey)
        Form {
            Section {
                Toggle("Use the AI assistant", isOn: $profile.aiEnabled)
                    .disabled(keyed.isEmpty)
            } footer: {
                Text("Reads meals in your own words, foods that aren't in the list, nutrition labels and meal photos, and works out their values.")
            }

            ForEach(AIProvider.allCases) { provider in
                ProviderKeySection(provider: provider, onChange: { testResult = nil })
            }

            Section {
                if keyed.count > 1 {
                    Picker("Logs meals", selection: $profile.aiProvider) {
                        ForEach(keyed) { provider in
                            Text(profile.aiModel(for: provider).name).tag(provider)
                        }
                    }
                }
                Toggle("Search the web for branded foods", isOn: $profile.aiWebSearch)
                Button {
                    Task { await test() }
                } label: {
                    HStack {
                        Text("Test the connection")
                        if testing { Spacer(); ProgressView() }
                    }
                }
                .disabled(!model.aiReady || testing)
                if let testResult {
                    Text(testResult).font(.footnote).foregroundStyle(.secondary)
                }
                if model.aiModelsWithKeys.count > 1 {
                    NavigationLink {
                        AICompareView()
                    } label: {
                        Label("Compare the models", systemImage: "rectangle.split.2x1")
                    }
                }
            } footer: {
                Text("What you type, say or photograph to log a meal is sent to the service that reads it (Anthropic or Google). Your diary, weight and Health data stay on this iPhone.")
            }

            Section {
                Toggle("Training coach chat", isOn: Binding(get: { model.training.profile().coachAIEnabled },
                                                            set: { model.setCoachAI($0) }))
                    .disabled(keyed.isEmpty)
            } footer: {
                Text("The coach uses the same model. It sends a training summary — days, goal, age, sex, weight rounded to the kg, your plan and recent check-ins — never your food diary, Health data or name.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(AssistantBackground())
        .navigationTitle(Text("AI assistant"))
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: profile.aiProvider) { testResult = nil }
    }

    private func test() async {
        guard let ai = model.mealAI else { return }
        testing = true
        defer { testing = false }
        do {
            let result = try await ai.read(text: "1 boiled egg", library: model.library, languageCode: "English")
            let names = result.items.map { L10n.name(en: $0.nameEn, ar: $0.nameAr) }
                .formatted(.list(type: .and).locale(L10n.locale))
            testResult = String(localized: "\(ai.model.name) connected. It read: \(names)")
        } catch let error as AIError {
            testResult = MealCaptureModel.message(for: error)
        } catch {
            testResult = MealCaptureModel.message(for: .badResponse)
        }
    }
}

/// One provider's key (saved in the Keychain, shown masked) and model choice.
private struct ProviderKeySection: View {
    @Environment(AppModel.self) private var model
    let provider: AIProvider
    var onChange: () -> Void
    @State private var key = ""

    var body: some View {
        @Bindable var profile = model.profile
        Section {
            if model.hasAIKey(provider) {
                LabeledContent("API key", value: maskedKey)
                Picker("Model", selection: provider == .anthropic ? $profile.claudeModel : $profile.geminiModel) {
                    ForEach(provider.models) { m in
                        Text(m.isFlagship ? "\(m.name) — most accurate" : "\(m.name) — lower cost").tag(m)
                    }
                }
                Button("Remove key", role: .destructive) {
                    model.setAPIKey("", for: provider)
                    onChange()
                }
            } else {
                SecureField("Paste the API key", text: $key)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit(save)
                Button("Save key", action: save)
                    .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        } header: {
            Text(provider == .anthropic ? "Claude — Anthropic" : "Gemini — Google")
        } footer: {
            Text(provider == .anthropic
                 ? "Create a key at console.anthropic.com. It stays in this iPhone's Keychain and isn't synced or included in backups."
                 : "Create a key at aistudio.google.com. It stays in this iPhone's Keychain and isn't synced or included in backups.")
        }
    }

    private func save() {
        guard !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        model.setAPIKey(key, for: provider)
        key = ""
        onChange()
    }

    private var maskedKey: String {
        _ = model.aiKeyRevision
        guard let key = APIKeyStore.read(provider), key.count > 8 else { return "••••" }
        return "••••" + key.suffix(4)
    }
}
