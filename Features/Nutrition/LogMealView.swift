import SwiftUI

/// Something that can be logged: a bundled food, a user food or a saved meal.
enum FoodChoice: Identifiable {
    case library(LibraryFood)
    case custom(FoodItem)
    case meal(MealTemplate)

    var id: String {
        switch self {
        case .library(let f): f.ref
        case .custom(let f): f.ref
        case .meal(let m): m.ref
        }
    }
}

/// "Log a meal": suggestions first, then saved meals, my foods and the library, all searchable.
struct LogMealView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var slot: MealSlot = .lunch
    @State private var query = ""
    @State private var choice: FoodChoice?
    @State private var showQuickAdd = false
    @State private var showNewFood = false
    @State private var loggedNote: String?
    var date: Date = .now

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Meal", selection: $slot) {
                        ForEach(model.profile.mealPattern.visibleSlots, id: \.self) { Text($0.title(in: model.profile.mealPattern)).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                if query.isEmpty, !suggestions.isEmpty {
                    Section("Suggested") {
                        ForEach(suggestions) { item in
                            SuggestionRow(item: item) {
                                model.log(item, slot: slot)
                                confirm(L10n.name(en: item.titleEn, ar: item.titleAr))
                            }
                        }
                    }
                }

                let meals = model.repository.meals().filter { matches($0.name, "") }
                if !meals.isEmpty {
                    Section("My meals") {
                        ForEach(meals) { meal in
                            Button { choice = .meal(meal) } label: {
                                FoodRow(title: meal.name, subtitle: String(localized: "\(meal.items?.count ?? 0) items"),
                                        macros: meal.totals)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                let mine = model.repository.customFoods().filter { matches($0.nameEn, $0.nameAr) }
                if !mine.isEmpty {
                    Section("My foods") {
                        ForEach(mine) { food in
                            Button { choice = .custom(food) } label: {
                                FoodRow(title: L10n.name(en: food.nameEn, ar: food.nameAr), subtitle: food.servingName,
                                        macros: food.macros)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Section(query.isEmpty ? "All foods" : "Results") {
                    ForEach(model.library.search(query, limit: query.isEmpty ? 40 : 60)) { food in
                        Button { choice = .library(food) } label: {
                            FoodRow(title: L10n.name(en: food.nameEn, ar: food.nameAr),
                                    subtitle: L10n.name(en: food.defaultServing.nameEn, ar: food.defaultServing.nameAr),
                                    macros: food.macros(grams: food.defaultServing.grams),
                                    approximate: food.approximate)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .searchable(text: $query, prompt: Text("Search foods"))
            .navigationTitle(Text("Log a meal"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button { showQuickAdd = true } label: { Label("Quick add macros", systemImage: "bolt") }
                        Button { showNewFood = true } label: { Label("New food from a label", systemImage: "doc.text.viewfinder") }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel(Text("Add"))
                }
            }
            .overlay(alignment: .bottom) {
                if let loggedNote {
                    Text(loggedNote)
                        .font(.callout.weight(.medium))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .glassEffect(.regular.tint(Theme.mint.opacity(0.35)), in: .capsule)
                        .padding(.bottom, 16)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .sheet(item: $choice) { choice in
                FoodAmountView(choice: choice, slot: slot, date: date) { title in confirm(title) }
                    .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showQuickAdd) {
                QuickAddView(slot: slot, date: date) { title in confirm(title) }
            }
            .sheet(isPresented: $showNewFood) {
                CustomFoodView()
            }
        }
        .onAppear { slot = model.snapshot.slot }
    }

    private var suggestions: [SuggestionItem] {
        guard let status = model.snapshot.status else { return [] }
        return model.coach.suggestions(remaining: status.remaining, slot: slot,
                                       mealsLeft: max(1, model.snapshot.mealsLeft.count))
    }

    private func matches(_ en: String, _ ar: String) -> Bool {
        guard !query.isEmpty else { return true }
        let q = SearchText.normalize(query)
        return SearchText.normalize(en + " " + ar).contains(q)
    }

    private func confirm(_ title: String) {
        withAnimation(.smooth) { loggedNote = String(localized: "Logged: \(title)") }
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            withAnimation(.smooth) { loggedNote = nil }
        }
    }
}

struct FoodRow: View {
    var title: String
    var subtitle: String
    var macros: Macros
    var approximate = false

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).foregroundStyle(.primary)
                HStack(spacing: 4) {
                    Text(subtitle)
                    if approximate { Text("· approx.") }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text("\(macros.protein.whole) g protein").font(.caption.weight(.medium)).foregroundStyle(Theme.mint)
                Text("\(macros.kcal.whole) kcal").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .contentShape(Rectangle())
    }
}

struct SuggestionRow: View {
    var item: SuggestionItem
    var onAdd: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.name(en: item.titleEn, ar: item.titleAr))
                Text(item.reasons.prefix(2).map(ReasonText.suggestion).joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(action: onAdd) {
                Image(systemName: "plus").frame(width: 28, height: 28)
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.circle)
            .tint(Theme.aqua.opacity(0.85))
            .accessibilityLabel(Text("Log \(L10n.name(en: item.titleEn, ar: item.titleAr))"))
        }
    }
}
