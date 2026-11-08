import SwiftUI

/// Log macros directly — the way the owner tracks today. Optionally keep it as a food.
struct QuickAddView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var slot: MealSlot
    var date: Date = .now
    var onLogged: (String) -> Void = { _ in }

    @State private var title = ""
    @State private var protein: Double?
    @State private var carbs: Double?
    @State private var fat: Double?
    @State private var kcal: Double?
    @State private var saveAsFood = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name (optional)", text: $title)
                    Picker("Meal", selection: $slot) {
                        ForEach(model.profile.mealPattern.visibleSlots, id: \.self) { Text($0.title(in: model.profile.mealPattern)).tag($0) }
                    }
                }
                Section {
                    NumberField(title: "Protein (g)", value: $protein)
                    NumberField(title: "Carbs (g)", value: $carbs)
                    NumberField(title: "Fat (g)", value: $fat)
                    NumberField(title: "Calories (optional)", value: $kcal)
                } footer: {
                    Text("Calories are worked out from the macros when left empty: \(computedKcal.whole) kcal.")
                }
                Section {
                    Toggle("Save to my foods", isOn: $saveAsFood)
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle(Text("Quick add"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { save() }.disabled(!isValid)
                }
            }
        }
    }

    private var computedKcal: Double {
        4 * (protein ?? 0) + 4 * (carbs ?? 0) + 9 * (fat ?? 0)
    }

    private var isValid: Bool {
        (protein ?? 0) + (carbs ?? 0) + (fat ?? 0) + (kcal ?? 0) > 0
    }

    private func save() {
        let name = title.trimmingCharacters(in: .whitespaces).isEmpty ? String(localized: "Quick add") : title
        let repo = model.repository
        repo.quickAdd(title: name, protein: protein ?? 0, carbs: carbs ?? 0, fat: fat ?? 0, kcal: kcal,
                      slot: slot, date: date)
        if saveAsFood {
            let food = FoodItem(nameEn: name, nameAr: name, servingName: String(localized: "1 serving"),
                                servingGrams: 100,
                                macros: Macros(kcal: (kcal ?? computedKcal).rounded(), protein: protein ?? 0,
                                               carbs: carbs ?? 0, fat: fat ?? 0))
            model.context.insert(food)
        }
        model.didChange()
        onLogged(name)
        dismiss()
    }
}

/// A decimal field that keeps an optional number.
struct NumberField: View {
    var title: LocalizedStringResource
    @Binding var value: Double?

    var body: some View {
        LabeledContent {
            TextField("0", value: $value, format: .number.locale(L10n.locale))
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 120)
        } label: {
            Text(title)
        }
    }
}
