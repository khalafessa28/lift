import SwiftUI

/// Training settings: the bar and plates for the plate calculator, and the RIR column (SPEC §7, phase 2 #8).
struct TrainingSettingsSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let _ = model.revision
        let profile = model.training.profile()
        Section {
            Toggle("Rate reps in reserve (RIR)", isOn: Binding(
                get: { profile.showRIR },
                set: { profile.showRIR = $0; model.workoutDidChange() }))
            Picker("Bar", selection: Binding(
                get: { profile.barWeightKg },
                set: { profile.barWeightKg = $0; model.workoutDidChange() })) {
                ForEach(PlateCalculator.standardBars, id: \.self) { kg in
                    Text("\(kg.decimals(1)) \(String(localized: WeightUnit.kg.title))").tag(kg)
                }
            }
            NavigationLink { PlatesEditor() } label: {
                LabeledContent("Plates", value: profile.plates.filter { $0.perSide > 0 }
                    .map { $0.kg.decimals(2) }.joined(separator: ", "))
            }
        } header: {
            Text("Training")
        } footer: {
            Text("RIR: how many more reps were possible at the end of a set. 0 = nothing left, 1–2 = hard, 3 or more = easy.")
        }
    }
}

/// How many of each plate the gym has, per side of the bar.
private struct PlatesEditor: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let _ = model.revision
        let profile = model.training.profile()
        let current = Dictionary(profile.plates.map { ($0.kg, $0.perSide) }, uniquingKeysWith: { a, _ in a })
        Form {
            Section {
                ForEach(PlateCalculator.standardPlates.map(\.kg), id: \.self) { kg in
                    Stepper(value: Binding(
                        get: { current[kg] ?? 0 },
                        set: { n in
                            var all = current
                            all[kg] = n
                            profile.plates = all.map { PlateStock(kg: $0.key, perSide: $0.value) }
                            model.workoutDidChange()
                        }), in: 0...10) {
                        LabeledContent("\(kg.decimals(2)) \(String(localized: WeightUnit.kg.title))",
                                       value: String(localized: "\((current[kg] ?? 0).text) per side"))
                    }
                }
            } footer: {
                Text("Set a plate to 0 if the gym doesn't have it.")
            }
            Section {
                Button("Reset to the standard set") {
                    profile.platesRaw = ""
                    model.workoutDidChange()
                }
            }
        }
        .navigationTitle(Text("Plates"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
