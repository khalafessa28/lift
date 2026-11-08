import SwiftUI

/// "My weight": log a weigh-in (and waist), see the latest ones.
struct WeightView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var weight: Double?
    @State private var waist: Double?

    var body: some View {
        let unit = model.profile.weightUnit
        NavigationStack {
            Form {
                Section {
                    NumberField(title: unit == .kg ? "Weight (kg)" : "Weight (lb)", value: $weight)
                    NumberField(title: "Waist (cm, optional)", value: $waist)
                } footer: {
                    Text("Weigh in the morning, before eating, for comparable numbers.")
                }
                let recent = model.repository.weights().suffix(5).reversed()
                if !recent.isEmpty {
                    Section("Recent") {
                        ForEach(Array(recent)) { w in
                            LabeledContent(w.date.formatted(.dateTime.day().month().locale(L10n.locale)),
                                           value: "\(unit.fromKg(w.kg).decimals(1)) \(String(localized: unit.title))")
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle(Text("My weight"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let weight, WeightUnit.isPlausible(kg: unit.toKg(weight)) else { return }
                        Task {
                            await model.logWeight(kg: unit.toKg(weight), waistCm: waist)
                            dismiss()
                        }
                    }
                    .disabled(!WeightUnit.isPlausible(kg: weight.map(unit.toKg)))
                }
            }
        }
    }
}
