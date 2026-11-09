import SwiftUI

/// Choose how much — quick amounts and serving chips — then add it to the meal tray or log it now.
struct FoodAmountView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var choice: FoodChoice
    var slot: MealSlot
    var date: Date = .now
    /// Adds the item to the tray; `logNow` asks the caller to log the whole tray immediately.
    var onAdd: (TrayItem, _ logNow: Bool) -> Void

    @State private var servingIndex = 0
    @State private var quantity = 1.0

    static let quickAmounts: [Double] = [0.5, 1, 1.5, 2, 3]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !conflicts.isEmpty {
                        Label {
                            Text("Contains \(AllergenText.list(conflicts)) — check the label.")
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill")
                        }
                        .font(.callout)
                        .foregroundStyle(Theme.amber)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.amber.opacity(0.12), in: .rect(cornerRadius: 16))
                    }

                    switch choice {
                    case .library(let food):
                        Text("Serving").font(.headline)
                        FlowLayout(spacing: 8) {
                            ForEach(food.servings.indices, id: \.self) { i in
                                chip(servingLabel(food.servings[i]), selected: servingIndex == i) { servingIndex = i }
                            }
                        }
                        amountPicker
                        if food.approximate {
                            Text("Values are an estimate for a typical home recipe.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    case .custom(let food):
                        Text(food.servingName).font(.headline)
                        amountPicker
                    case .meal(let meal):
                        ForEach(meal.sortedItems) { item in
                            FoodRow(title: L10n.name(en: item.title, ar: item.titleAr),
                                    subtitle: item.servingLabel, macros: item.macros)
                        }
                    }

                    GlassCard { MacroSummary(macros: item.macros) }
                }
                .padding(20)
            }
            .safeAreaInset(edge: .bottom) {
                // Always visible, even in the half-height sheet.
                HStack(spacing: 10) {
                    Button { onAdd(item, true); dismiss() } label: {
                        Text("Log now in \(String(localized: slot.title(in: model.profile.mealPattern)))")
                            .font(.subheadline).frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.glass)
                    Button { onAdd(item, false); dismiss() } label: {
                        Label("Add to meal", systemImage: "plus").frame(maxWidth: .infinity).padding(.vertical, 2)
                    }
                    .buttonStyle(GradientButtonStyle())
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.bar)
            }
            .navigationTitle(Text(item.title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    let favorite = model.profile.preferences.favorites.contains(choice.id)
                    Button { model.toggleFavorite(choice.id) } label: {
                        Image(systemName: favorite ? "heart.fill" : "heart")
                    }
                    .tint(Theme.magenta)
                    .accessibilityLabel(Text(favorite ? "Remove from favorites" : "Add to favorites"))
                }
            }
        }
    }

    private var item: TrayItem {
        TrayItem(choice: choice, servingIndex: servingIndex, quantity: quantity)
    }

    private var conflicts: Set<Allergen> {
        guard case .library(let food) = choice else { return [] }
        return model.profile.preferences.conflicts(food.allergenSet)
    }

    private var amountPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Amount").font(.headline)
            FlowLayout(spacing: 8) {
                ForEach(Self.quickAmounts, id: \.self) { q in
                    chip("× \(q.decimals(1))", selected: abs(quantity - q) < 0.01) { quantity = q }
                }
            }
            Stepper(value: $quantity, in: 0.25...10, step: 0.25) {
                Text("× \(quantity.decimals(2))").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
    }

    private func chip(_ text: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text).font(.subheadline.weight(selected ? .semibold : .regular))
                .padding(.horizontal, 4)
        }
        .buttonStyle(.glass)
        .tint(selected ? Theme.aqua : nil)
        .overlay { if selected { Capsule().stroke(Theme.aqua, lineWidth: 1.5) } }
    }

    private func servingLabel(_ s: LibraryServing) -> String {
        String(localized: "\(L10n.name(en: s.nameEn, ar: s.nameAr)) (\(s.grams.decimals(1)) g)")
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
