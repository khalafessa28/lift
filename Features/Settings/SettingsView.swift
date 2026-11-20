import SwiftUI
import UniformTypeIdentifiers

/// Profile, targets, activity, Health, reminder and data backup.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var exportURL: URL?
    @State private var importing = false
    @State private var importMessage: String?
    @AppStorage("palette") private var palette: String = AppPalette.violet.rawValue

    var body: some View {
        @Bindable var profile = model.profile
        NavigationStack {
            Form {
                Section("Profile") {
                    TextField("Your name", text: $profile.name)
                    Picker("Sex", selection: $profile.sex) {
                        ForEach(BiologicalSex.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Stepper(value: $profile.birthYear, in: 1940...2012) {
                        LabeledContent("Birth year", value: String(profile.birthYear))
                    }
                    Stepper(value: $profile.heightCm, in: 130...220, step: 1) {
                        LabeledContent("Height", value: String(localized: "\(profile.heightCm.whole) cm"))
                    }
                    Picker("Activity", selection: $profile.activity) {
                        ForEach(ActivityLevel.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    OverrideField(title: "Body fat (%)", value: $profile.bodyFatPercent)
                }

                Section {
                    Picker("Goal", selection: Binding(get: { profile.goal }, set: { newGoal in
                        profile.goal = newGoal
                        if !newGoal.paceOptions.isEmpty, !newGoal.paceOptions.contains(profile.weeklyRateKg) {
                            profile.weeklyRateKg = newGoal.paceOptions.first ?? 0.5
                        }
                        profile.goalStartDate = .now
                    })) {
                        ForEach(NutritionGoal.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    if profile.goal.usesPace {
                        Picker("Pace", selection: Binding(get: { profile.weeklyRateKg }, set: {
                            profile.weeklyRateKg = $0
                            profile.goalStartDate = .now
                        })) {
                            ForEach(profile.goal.paceOptions, id: \.self) { Text(PaceText.option($0)).tag($0) }
                        }
                        OverrideField(title: "Target weight (kg)", value: $profile.targetWeightKg)
                    }
                } header: {
                    Text("Goal")
                } footer: {
                    Text("The cumulative deficit restarts when the goal or pace changes. With a week of steps or active energy from Health, your burn is measured instead of estimated from the activity level. Your weight trend is used to check whether portions are logged accurately; it never lowers your targets.")
                }

                Section {
                    NavigationLink { AISettingsView() } label: {
                        LabeledContent {
                            if model.aiReady {
                                Text(verbatim: model.profile.aiModel.name)
                            } else {
                                Text("Off")
                            }
                        } label: {
                            Label("AI assistant", systemImage: "sparkles")
                        }
                    }
                    NavigationLink { FoodPreferencesView() } label: {
                        Label("Food preferences", systemImage: "heart.text.square")
                    }
                    Picker(selection: $profile.speechLanguage) {
                        Text("Automatic (\(SpeechLanguage.automatic.nativeName))").tag(SpeechLanguage.automatic)
                        Text(verbatim: SpeechLanguage.arabic.nativeName).tag(SpeechLanguage.arabic)
                        Text(verbatim: SpeechLanguage.english.nativeName).tag(SpeechLanguage.english)
                    } label: {
                        Label("Voice language", systemImage: "waveform")
                    }
                } footer: {
                    Text("Voice input listens for one language at a time, whatever the app's language. Holding the mic switches it too. Typing takes both.")
                }

                Section {
                    VStack(alignment: .leading) {
                        LabeledContent("Protein per kg", value: String(localized: "\(profile.proteinPerKg.decimals(1)) g"))
                        Slider(value: $profile.proteinPerKg, in: TargetSettings.proteinPerKgRange, step: 0.1)
                    }
                    VStack(alignment: .leading) {
                        LabeledContent("Fat per kg", value: String(localized: "\(profile.fatPerKg.decimals(1)) g"))
                        Slider(value: $profile.fatPerKg, in: TargetSettings.minFatPerKg...1.2, step: 0.1)
                    }
                    OverrideField(title: "Calories", value: $profile.kcalOverride)
                    OverrideField(title: "Protein (g)", value: $profile.proteinOverride)
                    OverrideField(title: "Carbs (g)", value: $profile.carbsOverride)
                    OverrideField(title: "Fat (g)", value: $profile.fatOverride)
                } header: {
                    Text("Targets")
                } footer: {
                    Text("Leave a fixed value empty to use the calculated one.")
                }

                Section("Appearance") {
                    Picker("Colours", selection: $palette) {
                        ForEach(AppPalette.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
                    }
                }

                Section("Activity") {
                    Stepper(value: $profile.stepGoal, in: 2000...30000, step: 500) {
                        LabeledContent("Daily step goal", value: profile.stepGoal.text)
                    }
                    Picker("Weight unit", selection: $profile.weightUnit) {
                        ForEach(WeightUnit.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                }

                TrainingSettingsSection()

                Section {
                    Toggle("Apple Health", isOn: Binding(
                        get: { profile.healthEnabled },
                        set: { on in
                            if on { Task { await model.connectHealth() } } else { profile.healthEnabled = false; model.didChange() }
                        }))
                    Toggle("Evening reminder", isOn: Binding(
                        get: { profile.reminderEnabled },
                        set: { on in Task { await model.setReminder(enabled: on) } }))
                    if profile.reminderEnabled {
                        Picker("Time", selection: $profile.reminderHour) {
                            ForEach(12...22, id: \.self) { h in
                                Text(timeLabel(hour: h)).tag(h)
                            }
                        }
                    }
                } header: {
                    Text("Health and reminders")
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("With Apple Health on, your weigh-ins and finished workouts are saved to Health too. Either can be switched off in the Health app.")
                        Text("The reminder only appears when some of the day's calories, protein, carbs or fat is still left that evening.")
                    }
                }

                Section {
                    if let exportURL {
                        ShareLink(item: exportURL) { Label("Export backup", systemImage: "square.and.arrow.up") }
                    }
                    Button { importing = true } label: { Label("Import data", systemImage: "square.and.arrow.down") }
                } header: {
                    Text("Your data")
                } footer: {
                    Text("Your diary and health data stay on this iPhone. A backup is one JSON file you keep yourself.")
                }

                Section {
                    DisclaimerText()
                    Text("Food values: USDA FoodData Central (public domain). Home dishes are estimates.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .listRowBackground(Color.clear)
            }
            .navigationTitle(Text("Settings"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        model.didChange()
                        dismiss()
                    }
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                importFile(result)
            }
            .alert(Text("Import"), isPresented: Binding(get: { importMessage != nil }, set: { if !$0 { importMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(importMessage ?? "")
            }
            .task { prepareExport() }
        }
    }

    private func timeLabel(hour: Int) -> String {
        let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: .now) ?? .now
        return date.formatted(.dateTime.hour().minute().locale(L10n.locale))
    }

    private func prepareExport() {
        guard let data = try? DataTransfer.export(model.repository) else { return }
        let name = "lift-backup-\(Date.now.formatted(.iso8601.year().month().day())).json"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        if (try? data.write(to: url, options: .atomic)) != nil { exportURL = url }
    }

    private func importFile(_ result: Result<URL, any Error>) {
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let summary = try DataTransfer.importData(Data(contentsOf: url), into: model.repository)
            model.didChange()
            importMessage = String(localized: "Imported \(summary.entries.text) entries, \(summary.weights.text) weigh-ins and \(summary.foods.text) foods.")
        } catch {
            importMessage = String(localized: "That file couldn't be read. Check that it's a Lift JSON file.")
        }
    }
}

/// An optional fixed target: empty means "use the calculated value".
struct OverrideField: View {
    var title: LocalizedStringResource
    @Binding var value: Double?

    var body: some View {
        LabeledContent {
            TextField("Auto", value: $value, format: .number.locale(L10n.locale))
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 110)
        } label: {
            Text(title)
        }
    }
}
