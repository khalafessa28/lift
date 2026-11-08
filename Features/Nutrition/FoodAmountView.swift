import SwiftUI

/// Choose how much, see the macros, add to the meal.
struct FoodAmountView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var choice: FoodChoice
    var slot: MealSlot
    var date: Date = .now
    var onLogged: (String) -> Void = { _ in }

    @State private var servingIndex = 0
    @State private var quantity = 1.0

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    switch choice {
                    case .library(let food):
                        Picker("Serving", selection: $servingIndex) {
                            ForEach(food.servings.indices, id: \.self) { i in
                                Text(servingLabel(food.servings[i])).tag(i)
                            }
                        }
                        quantityStepper
                        if food.approximate {
                            Text("Values are an estimate for a typical home recipe.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    case .custom(let food):
                        LabeledContent("Serving", value: food.servingName)
                        quantityStepper
                    case .meal(let meal):
                        ForEach(meal.sortedItems) { item in
                            LabeledContent(L10n.name(en: item.title, ar: item.titleAr),
                                           value: String(localized: "\(item.kcal.whole) kcal"))
                        }
                    }
                }

                Section {
                    MacroSummary(macros: macros)
                        .listRowBackground(Color.clear)
                }

                Section {
                    Button {
                        log()
                    } label: {
                        Text("Add to \(String(localized: slot.title(in: model.profile.mealPattern)).lowercased(with: L10n.locale))")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(GradientButtonStyle())
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle(Text(title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }

    private var quantityStepper: some View {
        Stepper(value: $quantity, in: 0.5...10, step: 0.5) {
            LabeledContent("Amount", value: "× \(quantity.decimals(1))")
        }
    }

    private var title: String {
        switch choice {
        case .library(let f): L10n.name(en: f.nameEn, ar: f.nameAr)
        case .custom(let f): L10n.name(en: f.nameEn, ar: f.nameAr)
        case .meal(let m): m.name
        }
    }

    private func servingLabel(_ s: LibraryServing) -> String {
        String(localized: "\(L10n.name(en: s.nameEn, ar: s.nameAr)) (\(s.grams.decimals(1)) g)")
    }

    private var macros: Macros {
        switch choice {
        case .library(let f):
            let serving = f.servings[min(servingIndex, f.servings.count - 1)]
            return f.macros(grams: serving.grams * quantity)
        case .custom(let f):
            return f.macros * quantity
        case .meal(let m):
            return m.totals
        }
    }

    private func log() {
        let repo = model.repository
        switch choice {
        case .library(let f):
            repo.logLibraryFood(f, serving: f.servings[min(servingIndex, f.servings.count - 1)],
                                quantity: quantity, slot: slot, date: date)
        case .custom(let f):
            repo.logCustomFood(f, quantity: quantity, slot: slot, date: date)
        case .meal(let m):
            repo.logMeal(m, slot: slot, date: date)
        }
        model.didChange()
        onLogged(title)
        dismiss()
    }
}

/// Four numbers in a row: calories, protein, carbs, fat.
struct MacroSummary: View {
    var macros: Macros

    var body: some View {
        HStack {
            cell("kcal", macros.kcal, Theme.frost)
            cell("Protein", macros.protein, Theme.protein)
            cell("Carbs", macros.carbs, Theme.carbs)
            cell("Fat", macros.fat, Theme.fat)
        }
    }

    private func cell(_ title: LocalizedStringResource, _ value: Double, _ color: Color) -> some View {
        VStack(spacing: 4) {
            Text(value.whole).font(.title3.weight(.semibold).monospacedDigit()).foregroundStyle(color)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}
