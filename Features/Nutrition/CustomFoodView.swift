import SwiftUI

/// A new food from a nutrition label (values per serving).
struct CustomFoodView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var servingName = ""
    @State private var grams: Double? = 100
    @State private var kcal: Double?
    @State private var protein: Double?
    @State private var carbs: Double?
    @State private var fat: Double?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Food name", text: $name)
                    TextField("Serving, e.g. 1 bar", text: $servingName)
                    NumberField(title: "Serving size (g)", value: $grams)
                }
                Section {
                    NumberField(title: "Calories", value: $kcal)
                    NumberField(title: "Protein (g)", value: $protein)
                    NumberField(title: "Carbs (g)", value: $carbs)
                    NumberField(title: "Fat (g)", value: $fat)
                } header: {
                    Text("Per serving")
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle(Text("New food"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func save() {
        var macros = Macros(protein: protein ?? 0, carbs: carbs ?? 0, fat: fat ?? 0)
        macros.kcal = (kcal ?? macros.kcalFromMacros).rounded()
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let food = FoodItem(nameEn: trimmed, nameAr: trimmed,
                            servingName: servingName.isEmpty ? String(localized: "1 serving") : servingName,
                            servingGrams: grams ?? 100, macros: macros)
        model.context.insert(food)
        model.didChange()
        dismiss()
    }
}
