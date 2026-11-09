import SwiftUI

/// The AI meal assistant: on/off, the owner's API key, model and web search (SPEC §18.3).
struct AISettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var key = ""
    @State private var hasKey = APIKeyStore.hasKey
    @State private var testing = false
    @State private var testResult: String?

    var body: some View {
        @Bindable var profile = model.profile
        Form {
            Section {
                Toggle("Use the AI assistant", isOn: $profile.aiEnabled)
                    .disabled(!hasKey)
            } footer: {
                Text("Reads meals in your own words, foods that aren't in the list, nutrition labels and meal photos, and works out their values.")
            }

            Section {
                if hasKey {
                    LabeledContent("API key", value: maskedKey)
                    Button("Remove key", role: .destructive) {
                        model.setAPIKey("")
                        profile.aiEnabled = false
                        hasKey = false
                        testResult = nil
                    }
                } else {
                    SecureField("Paste the API key", text: $key)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Save key") {
                        model.setAPIKey(key)
                        key = ""
                        hasKey = APIKeyStore.hasKey
                    }
                    .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            } header: {
                Text("Anthropic API key")
            } footer: {
                Text("Create a key at console.anthropic.com. It stays in this iPhone's Keychain and isn't synced or included in backups.")
            }

            Section {
                Picker("Model", selection: $profile.aiModel) {
                    Text("Claude Opus 5.5 — most accurate").tag(AIModel.opus)
                    Text("Claude Haiku 5.5 — lower cost").tag(AIModel.haiku)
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
            } footer: {
                Text("What you type, say or photograph to log a meal is sent to Anthropic to read it. Your diary, weight and Health data stay on this iPhone.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(AssistantBackground())
        .navigationTitle(Text("AI assistant"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var maskedKey: String {
        guard let key = APIKeyStore.read(), key.count > 8 else { return "••••" }
        return "••••" + key.suffix(4)
    }

    private func test() async {
        guard let ai = model.mealAI else { return }
        testing = true
        defer { testing = false }
        do {
            let result = try await ai.read(text: "1 boiled egg", library: model.library, languageCode: "English")
            let names = result.items.map { L10n.name(en: $0.nameEn, ar: $0.nameAr) }
                .formatted(.list(type: .and).locale(L10n.locale))
            testResult = String(localized: "Connected. It read: \(names)")
        } catch let error as AIError {
            testResult = MealCaptureModel.message(for: error)
        } catch {
            testResult = MealCaptureModel.message(for: .badResponse)
        }
    }
}
