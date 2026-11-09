import SwiftUI

/// One item waiting in the meal tray before it is logged (SPEC §16).
struct TrayItem: Identifiable {
    let id = UUID()
    var choice: FoodChoice
    var servingIndex: Int = 0
    var quantity: Double = 1

    var title: String {
        switch choice {
        case .library(let f): L10n.name(en: f.nameEn, ar: f.nameAr)
        case .custom(let f): L10n.name(en: f.nameEn, ar: f.nameAr)
        case .meal(let m): m.name
        }
    }

    var macros: Macros {
        switch choice {
        case .library(let f):
            return f.macros(grams: f.servings[min(servingIndex, f.servings.count - 1)].grams * quantity)
        case .custom(let f):
            return f.macros * quantity
        case .meal(let m):
            return m.totals
        }
    }

    var detail: String {
        switch choice {
        case .library(let f):
            let s = f.servings[min(servingIndex, f.servings.count - 1)]
            return "\(quantity.decimals(1)) × \(L10n.name(en: s.nameEn, ar: s.nameAr))"
        case .custom(let f):
            return "\(quantity.decimals(1)) × \(f.servingName)"
        case .meal:
            return String(localized: "Saved meal")
        }
    }

    /// Writes this item to the log.
    @MainActor
    func log(into repo: NutritionRepository, slot: MealSlot, date: Date) {
        switch choice {
        case .library(let f):
            repo.logLibraryFood(f, serving: f.servings[min(servingIndex, f.servings.count - 1)],
                                quantity: quantity, slot: slot, date: date)
        case .custom(let f):
            repo.logCustomFood(f, quantity: quantity, slot: slot, date: date)
        case .meal(let m):
            repo.logMeal(m, slot: slot, date: date)
        }
    }
}

/// The bar above the keyboard area showing the tray and a "Log meal" button.
struct MealTrayBar: View {
    var items: [TrayItem]
    var onShow: () -> Void
    var onLog: () -> Void

    var body: some View {
        let total = items.map(\.macros).sum()
        HStack(spacing: 12) {
            Button(action: onShow) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(items.count.text) items in this meal").font(.subheadline.weight(.semibold))
                    Text("\(total.kcal.whole) kcal · \(total.protein.whole) g protein")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            Button("Log meal", action: onLog)
                .buttonStyle(GradientButtonStyle())
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .glassEffect(.regular.tint(Theme.glow.opacity(0.3)), in: .rect(cornerRadius: 26))
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }
}

/// Review and remove tray items.
struct MealTraySheet: View {
    @Binding var items: [TrayItem]
    var onLog: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(items) { item in
                    FoodRow(title: item.title, subtitle: item.detail, macros: item.macros)
                }
                .onDelete { items.remove(atOffsets: $0) }
                Section {
                    MacroSummary(macros: items.map(\.macros).sum()).listRowBackground(Color.clear)
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle(Text("This meal"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Log meal") { onLog(); dismiss() }.disabled(items.isEmpty)
                }
            }
        }
    }
}
