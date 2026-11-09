import SwiftUI

/// A new food (values per serving). The owner gives the name and the amount; the assistant works out the
/// values, or they're copied from a label (SPEC §18.1).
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
    @State private var working = false
    @State private var note: String?
    @State private var showValues = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Food name", text: $name)
                    TextField("Serving, e.g. 1 piece", text: $servingName)
                    NumberField(title: "Serving size (g)", value: $grams)
                }

                if model.aiReady {
                    Section {
                        Button {
                            Task { await calculate() }
                        } label: {
                            HStack {
                                Label("Work out the values", systemImage: "sparkles")
                                if working { Spacer(); ProgressView() }
                            }
                        }
                        .disabled(working || name.trimmingCharacters(in: .whitespaces).isEmpty)
                        if let note { Text(note).font(.footnote).foregroundStyle(.secondary) }
                    } footer: {
                        Text("The assistant works them out from the name and the serving size. They stay editable.")
                    }
                }

                Section {
                    DisclosureGroup(isExpanded: Binding(get: { showValues || !model.aiReady || kcal != nil },
                                                        set: { showValues = $0 })) {
                        NumberField(title: "Calories", value: $kcal)
                        NumberField(title: "Protein (g)", value: $protein)
                        NumberField(title: "Carbs (g)", value: $carbs)
                        NumberField(title: "Fat (g)", value: $fat)
                    } label: {
                        Text("Values per serving")
                    }
                } footer: {
                    if !model.aiReady {
                        Text("Copy them from the label. With the AI assistant on (Settings), it can work them out from the name instead.")
                    }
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

    private func calculate() async {
        guard let ai = model.mealAI else { return }
        working = true
        note = nil
        defer { working = false }
        let size = grams ?? 100
        let unit = servingName.trimmingCharacters(in: .whitespaces)
        let text = "\(name) — \(unit.isEmpty ? "" : unit + ", ")\(Int(size.rounded())) g"
        do {
            let result = try await ai.read(text: text, library: model.library,
                                           languageCode: L10n.isArabic ? "Arabic" : "English")
            guard let first = result.items.first else {
                note = MealCaptureModel.message(for: .noResult)
                return
            }
            let item = MealDraftBuilder.item(from: first, library: model.library, ownFoods: [])
            let values = item.per100g * (size / 100)
            kcal = values.kcal.rounded()
            protein = (values.protein * 10).rounded() / 10
            carbs = (values.carbs * 10).rounded() / 10
            fat = (values.fat * 10).rounded() / 10
            note = item.note.isEmpty ? nil : item.note
        } catch let error as AIError {
            note = MealCaptureModel.message(for: error)
        } catch {
            note = MealCaptureModel.message(for: .badResponse)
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
