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

/// "Log a meal" (SPEC §16): quick picks and past meals first, then suggestions, my meals, my foods and
/// the library — all searchable. Items collect in a meal tray and are logged together.
struct LogMealView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var slot: MealSlot = .breakfast
    @State private var query = ""
    @State private var choice: FoodChoice?
    @State private var tray: [TrayItem] = []
    @State private var showTray = false
    @State private var showQuickAdd = false
    @State private var showNewFood = false
    @State private var loggedNote: String?
    var date: Date = .now
    /// Opens with this search, e.g. a word the meal assistant didn't find.
    var initialQuery = ""

    var body: some View {
        let _ = model.revision
        let prefs = model.profile.preferences

        NavigationStack {
            List {
                Section {
                    Picker("Meal", selection: $slot) {
                        ForEach(MealSlot.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                if query.isEmpty {
                    let picks = quickPicks(prefs: prefs)
                    if !picks.isEmpty {
                        Section("Quick picks") {
                            ForEach(picks) { pick in
                                choiceRow(pick, prefs: prefs, favorite: prefs.favorites.contains(pick.id))
                            }
                        }
                    }

                    let recent = model.repository.recentMeals(now: date)
                    if !recent.isEmpty {
                        Section("Log a past meal again") {
                            ForEach(recent, id: \.key) { meal in
                                RecentMealRow(key: meal.key, entries: meal.entries) {
                                    model.repository.relog(meal.entries, slot: slot, date: date)
                                    model.didChange()
                                    confirm(String(localized: "\(meal.entries.count.text) items"))
                                }
                            }
                        }
                    }

                    if !suggestions.isEmpty {
                        Section("Suggested") {
                            ForEach(suggestions) { item in
                                SuggestionRow(item: item) {
                                    model.log(item, slot: slot)
                                    confirm(L10n.name(en: item.titleEn, ar: item.titleAr))
                                }
                                .contextMenu {
                                    Button { model.setDisliked(item.ref, true) } label: {
                                        Label("Don't suggest this", systemImage: "hand.thumbsdown")
                                    }
                                }
                            }
                        }
                    }
                }

                let meals = model.repository.meals().filter { matches($0.name, "") }
                if !meals.isEmpty {
                    Section("My meals") {
                        ForEach(meals) { meal in choiceRow(.meal(meal), prefs: prefs) }
                    }
                }

                let mine = model.repository.customFoods().filter { matches($0.nameEn, $0.nameAr) }
                if !mine.isEmpty {
                    Section("My foods") {
                        ForEach(mine) { food in choiceRow(.custom(food), prefs: prefs) }
                    }
                }

                Section(query.isEmpty ? "All foods" : "Results") {
                    ForEach(model.library.search(query, limit: query.isEmpty ? 40 : 60)) { food in
                        choiceRow(.library(food), prefs: prefs)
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
            .safeAreaInset(edge: .bottom) {
                if !tray.isEmpty {
                    MealTrayBar(items: tray, onShow: { showTray = true }, onLog: logTray)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .overlay(alignment: .top) {
                if let loggedNote {
                    Text(loggedNote)
                        .font(.callout.weight(.medium))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .glassEffect(.regular.tint(Theme.mint.opacity(0.35)), in: .capsule)
                        .padding(.top, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(.smooth, value: tray.count)
            .sheet(item: $choice) { choice in
                FoodAmountView(choice: choice, slot: slot, date: date) { item, logNow in
                    tray.append(item)
                    if logNow { logTray() }
                }
                .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showTray) {
                MealTraySheet(items: $tray, onLog: logTray).presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showQuickAdd) {
                QuickAddView(slot: slot, date: date) { title in confirm(title) }
            }
            .sheet(isPresented: $showNewFood) {
                CustomFoodView()
            }
        }
        .onAppear {
            slot = Calendar.current.isDateInToday(date) ? model.snapshot.slot : MealTime.defaultSlot(at: date)
            if query.isEmpty { query = initialQuery }
        }
    }

    // MARK: Rows

    private func choiceRow(_ choice: FoodChoice, prefs: FoodPreferences, favorite: Bool = false) -> some View {
        Button { self.choice = choice } label: {
            switch choice {
            case .library(let food):
                FoodRow(title: L10n.name(en: food.nameEn, ar: food.nameAr),
                        subtitle: L10n.name(en: food.defaultServing.nameEn, ar: food.defaultServing.nameAr),
                        macros: food.macros(grams: food.defaultServing.grams),
                        approximate: food.approximate, favorite: favorite,
                        warning: prefs.conflicts(food.allergenSet))
            case .custom(let food):
                FoodRow(title: L10n.name(en: food.nameEn, ar: food.nameAr), subtitle: food.servingName,
                        macros: food.macros, favorite: favorite)
            case .meal(let meal):
                FoodRow(title: meal.name, subtitle: String(localized: "\(meal.items?.count ?? 0) items"),
                        macros: meal.totals, favorite: favorite)
            }
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing) {
            Button {
                tray.append(TrayItem(choice: choice))
            } label: { Label("Add to meal", systemImage: "plus") }
            .tint(Theme.aqua)
        }
        .swipeActions(edge: .leading) {
            Button { model.toggleFavorite(choice.id) } label: {
                Label(favorite ? "Remove from favorites" : "Add to favorites", systemImage: favorite ? "heart.slash" : "heart")
            }
            .tint(Theme.magenta)
        }
    }

    // MARK: Data

    /// Favourites, then most-used foods (SPEC §16).
    private func quickPicks(prefs: FoodPreferences) -> [FoodChoice] {
        let usage = model.repository.usage(now: date)
        let refs = QuickPicks.rank(counts: usage.counts, lastUsed: usage.lastUsed, favorites: prefs.favorites)
        return refs.compactMap(resolve)
    }

    private func resolve(_ ref: String) -> FoodChoice? {
        if let food = model.library.food(ref: ref) { return .library(food) }
        if let food = model.repository.customFood(ref: ref) { return .custom(food) }
        if let meal = model.repository.meals().first(where: { $0.ref == ref }) { return .meal(meal) }
        return nil
    }

    private var suggestions: [SuggestionItem] {
        guard let status = model.snapshot.status else { return [] }
        return model.coach.suggestions(remaining: status.remaining, slot: slot,
                                       mealsLeft: max(1, model.snapshot.mealsLeft), weightKg: model.snapshot.weightKg)
    }

    private func matches(_ en: String, _ ar: String) -> Bool {
        guard !query.isEmpty else { return true }
        let q = SearchText.normalize(query)
        return SearchText.normalize(en + " " + ar).contains(q)
    }

    private func logTray() {
        guard !tray.isEmpty else { return }
        let repo = model.repository
        for item in tray { item.log(into: repo, slot: slot, date: date) }
        let count = tray.count
        tray.removeAll()
        model.didChange()
        confirm(String(localized: "\(count.text) items"))
    }

    private func confirm(_ title: String) {
        withAnimation(.smooth) { loggedNote = String(localized: "Logged: \(title)") }
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            withAnimation(.smooth) { loggedNote = nil }
        }
    }
}

/// "Yesterday · Maghrib meal — 3 items · 820 kcal" with a one-tap "log again".
struct RecentMealRow: View {
    var key: RecentMealKey
    var entries: [FoodLogEntry]
    var onLog: () -> Void

    var body: some View {
        let total = entries.map(\.macros).sum()
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("\(key.day.formatted(.dateTime.weekday(.wide).locale(L10n.locale))) · \(String(localized: key.slot.title))")
                    .font(.subheadline.weight(.semibold))
                Text(entries.map { L10n.name(en: $0.title, ar: $0.titleAr) }.formatted(.list(type: .and).locale(L10n.locale)))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                Text("\(total.kcal.whole) kcal · \(total.protein.whole) g protein")
                    .font(.caption.monospacedDigit()).foregroundStyle(Theme.mint)
            }
            Spacer()
            Button(action: onLog) {
                Image(systemName: "arrow.counterclockwise").frame(width: 30, height: 30)
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.circle)
            .tint(Theme.aqua.opacity(0.85))
            .accessibilityLabel(Text("Log again"))
        }
    }
}

struct FoodRow: View {
    var title: String
    var subtitle: String
    var macros: Macros
    var approximate = false
    var favorite = false
    var warning: Set<Allergen> = []

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    if favorite { Image(systemName: "heart.fill").font(.caption2).foregroundStyle(Theme.magenta) }
                    Text(title).foregroundStyle(.primary)
                }
                HStack(spacing: 4) {
                    Text(subtitle)
                    if approximate { Text("· approx.") }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                if !warning.isEmpty {
                    Label { Text(AllergenText.list(warning)) } icon: { Image(systemName: "exclamationmark.triangle.fill") }
                        .font(.caption2).foregroundStyle(Theme.amber)
                }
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
