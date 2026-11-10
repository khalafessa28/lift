import SwiftUI

/// "Track my diet": a day's totals vs targets, the coach's advice and the diary by meal.
struct DietView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    /// False when shown as a tab.
    var showsDone = true
    @State private var day = Date.now
    @State private var editing: FoodLogEntry?
    @State private var showLog = false
    @State private var showReasons = false
    @State private var mealToSave: MealSlot?
    @State private var mealName = ""

    var body: some View {
        let _ = model.revision
        let calendar = model.calendar
        let entries = model.repository.entries(on: day)
        let eaten = entries.map(\.macros).sum()
        let targets = model.coach.targets()?.0
        let isToday = calendar.isDateInToday(day)

        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    dayNavigator(calendar: calendar)

                    if let targets {
                        summary(eaten: eaten, targets: targets)
                        completeness(entries: entries, targetKcal: targets.macros.kcal)
                        if isToday, let other = model.otherAppsToday, other.kcal > 0 {
                            GlassCard {
                                Label("From other apps (Health)", systemImage: "heart.text.square").font(.headline)
                                Text("\(other.kcal.whole) kcal · \(other.protein.whole) g protein logged in other apps today.")
                                    .font(.callout).foregroundStyle(.secondary)
                                Button("Add to my log") { model.importOtherAppsToday() }
                                    .buttonStyle(.glass)
                            }
                        }
                        coach(eaten: eaten, target: targets.macros, isToday: isToday)
                    }

                    // Everything logged is shown, grouped by category; nothing is expected per day.
                    let slots = MealSlot.allCases.filter { slot in entries.contains { $0.slot == slot } }
                    if slots.isEmpty {
                        GlassCard { Text("Nothing logged").font(.callout).foregroundStyle(.secondary) }
                    }
                    ForEach(slots, id: \.self) { slot in
                        slotCard(slot, entries: entries.filter { $0.slot == slot })
                    }

                    HStack(spacing: 12) {
                        Button { showLog = true } label: {
                            Label("Log a meal", systemImage: "plus").frame(maxWidth: .infinity).padding(.vertical, 6)
                        }
                        .buttonStyle(GradientButtonStyle())

                        if entries.isEmpty {
                            Button { copyYesterday() } label: {
                                Label("Copy yesterday", systemImage: "doc.on.doc").frame(maxWidth: .infinity).padding(.vertical, 6)
                            }
                            .buttonStyle(.glass)
                        }
                    }

                    DisclaimerText().padding(.top, 8)
                }
                .padding(16)
            }
            .background(AssistantBackground())
            .navigationTitle(Text("Daily report"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if showsDone {
                    ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                }
            }
            .sheet(item: $editing) { entry in
                EntryEditView(entry: entry).presentationDetents([.medium])
            }
            .sheet(isPresented: $showLog) {
                MealCaptureView(date: logDate(calendar: calendar))
            }
            .sheet(isPresented: $showReasons) {
                if let targets { TargetReasonsView(targets: targets).presentationDetents([.medium, .large]) }
            }
            .alert(Text("Save as a meal"), isPresented: Binding(get: { mealToSave != nil }, set: { if !$0 { mealToSave = nil } })) {
                TextField("Meal name", text: $mealName)
                Button("Save") { saveMeal(entries: entries) }
                Button("Cancel", role: .cancel) { mealToSave = nil }
            }
        }
    }

    private func dayNavigator(calendar: Calendar) -> some View {
        HStack {
            Button { shift(-1, calendar) } label: { Image(systemName: "chevron.backward").frame(width: 36, height: 36) }
                .buttonStyle(.glass).buttonBorderShape(.circle)
                .accessibilityLabel(Text("Previous day"))
            Spacer()
            Text(calendar.isDateInToday(day) ? String(localized: "Today")
                 : day.formatted(.dateTime.weekday(.wide).day().month().locale(L10n.locale)))
                .font(.headline)
            Spacer()
            Button { shift(1, calendar) } label: { Image(systemName: "chevron.forward").frame(width: 36, height: 36) }
                .buttonStyle(.glass).buttonBorderShape(.circle)
                .disabled(calendar.isDateInToday(day))
                .accessibilityLabel(Text("Next day"))
        }
    }

    private func summary(eaten: Macros, targets: NutritionTargets) -> some View {
        GlassCard {
            HStack(spacing: 18) {
                CalorieRing(eaten: eaten.kcal, target: targets.macros.kcal)
                    .frame(width: 118, height: 118)
                VStack(spacing: 12) {
                    MacroBar(title: "Protein", eaten: eaten.protein, target: targets.macros.protein, color: Theme.protein)
                    MacroBar(title: "Carbs", eaten: eaten.carbs, target: targets.macros.carbs, color: Theme.carbs)
                    MacroBar(title: "Fat", eaten: eaten.fat, target: targets.macros.fat, color: Theme.fat)
                }
            }
            Button { showReasons = true } label: {
                Label("Why these targets?", systemImage: "info.circle").font(.footnote)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.aqua)
        }
    }

    /// "Is this day's log complete?" — only complete days count in the deficit (SPEC §15.2).
    private func completeness(entries: [FoodLogEntry], targetKcal: Double) -> some View {
        let repo = model.repository
        let complete = repo.isComplete(entries: entries, on: day, targetKcal: targetKcal)
        let manual = repo.completionOverride(on: day) != nil
        return GlassCard(padding: 14) {
            Toggle(isOn: Binding(get: { complete }, set: { value in
                repo.setCompletion(value, on: day)
                model.didChange()
            })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Day log complete").font(.subheadline.weight(.semibold))
                    Text(manual ? String(localized: "Set by you") :
                            String(localized: "Automatic: at least half the target logged"))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if manual {
                Button("Use automatic") {
                    repo.setCompletion(nil, on: day)
                    model.didChange()
                }
                .font(.caption)
            }
        }
    }

    @ViewBuilder
    private func coach(eaten: Macros, target: Macros, isToday: Bool) -> some View {
        let status = GapAnalyzer.status(eaten: eaten, target: target)
        let plan = isToday ? model.snapshot.compensation : nil
        let lines = coachLines(status: status, plan: plan, isToday: isToday)
        if !lines.isEmpty {
            GlassCard {
                Label("Coach", systemImage: "sparkles").font(.headline).foregroundStyle(Theme.mint)
                ForEach(lines, id: \.self) { line in
                    Text(line).font(.callout).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func coachLines(status: DayStatus, plan: CompensationPlan?, isToday: Bool) -> [String] {
        var lines: [String] = []
        if !isToday {
            lines += DayFlag.allCases.filter(status.flags.contains).map(ReasonText.flag)
        }
        if let plan {
            lines += plan.actions.map(ReasonText.action)
            lines += plan.notes.map(ReasonText.note)
            if plan.uncoveredKcal > 0 { lines.append(ReasonText.uncovered) }
        }
        return lines
    }

    private func slotCard(_ slot: MealSlot, entries: [FoodLogEntry]) -> some View {
        GlassCard(padding: 16) {
            HStack {
                Label { Text(slot.title) } icon: { Image(systemName: slot.symbol) }
                    .font(.headline)
                Spacer()
                Text("\(entries.map(\.kcal).reduce(0, +).whole) kcal")
                    .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                if !entries.isEmpty {
                    Menu {
                        Button { mealName = String(localized: slot.title); mealToSave = slot } label: {
                            Label("Save as a meal", systemImage: "square.and.arrow.down")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle").foregroundStyle(.secondary)
                    }
                    .accessibilityLabel(Text("More"))
                }
            }
            if entries.isEmpty {
                Text("Nothing logged").font(.callout).foregroundStyle(.tertiary)
            } else {
                ForEach(entries) { entry in
                    Button { editing = entry } label: {
                        FoodRow(title: L10n.name(en: entry.title, ar: entry.titleAr), subtitle: subtitle(entry),
                                macros: entry.macros)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button(role: .destructive) { model.delete(entry) } label: { Label("Delete", systemImage: "trash") }
                    }
                }
            }
        }
    }

    /// The amount, and which AI model read the item when one did (to compare models, SPEC §18.3).
    private func subtitle(_ e: FoodLogEntry) -> String {
        let label = L10n.name(en: e.servingLabel, ar: e.servingLabelAr)
        let amount = label.isEmpty
            ? (e.source == .import ? String(localized: "Imported") : String(localized: "Quick add"))
            : (e.servings == 1 ? label : "\(e.servings.decimals(1)) × \(label)")
        guard let ai = e.aiModel else { return amount }
        return "\(amount) · \(ai.name)"
    }

    private func shift(_ days: Int, _ calendar: Calendar) {
        if let d = calendar.date(byAdding: .day, value: days, to: day) { withAnimation(.smooth) { day = d } }
    }

    private func logDate(calendar: Calendar) -> Date {
        calendar.isDateInToday(day) ? .now
            : calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day
    }

    private func copyYesterday() {
        guard let yesterday = model.calendar.date(byAdding: .day, value: -1, to: day) else { return }
        model.repository.copyDay(from: yesterday, to: day)
        model.didChange()
    }

    private func saveMeal(entries: [FoodLogEntry]) {
        guard let slot = mealToSave else { return }
        let name = mealName.trimmingCharacters(in: .whitespaces)
        model.repository.saveMeal(name: name.isEmpty ? String(localized: slot.title) : name, slot: slot,
                                  from: entries.filter { $0.slot == slot })
        model.didChange()
        mealToSave = nil
    }
}

/// Change the amount or meal of a logged item, or delete it.
struct EntryEditView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Bindable var entry: FoodLogEntry
    @State private var servings = 1.0

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Meal", selection: $entry.slot) {
                        ForEach(MealSlot.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Stepper(value: $servings, in: 0.25...20, step: 0.25) {
                        LabeledContent("Amount", value: "× \(servings.decimals(2))")
                    }
                }
                Section {
                    MacroSummary(macros: entry.macros * (entry.servings > 0 ? servings / entry.servings : 1))
                        .listRowBackground(Color.clear)
                }
                Section {
                    Button("Delete", role: .destructive) {
                        model.delete(entry)
                        dismiss()
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle(Text(L10n.name(en: entry.title, ar: entry.titleAr)))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        entry.rescale(to: servings)
                        model.didChange()
                        dismiss()
                    }
                }
            }
            .onAppear { servings = entry.servings }
        }
    }
}

/// "Why this number?" for each target (SPEC §10.1).
struct TargetReasonsView: View {
    var targets: NutritionTargets

    var body: some View {
        NavigationStack {
            List {
                section("Calories", value: String(localized: "\(targets.macros.kcal.whole) kcal"), reasons: targets.kcalReasons)
                section("Protein", value: String(localized: "\(targets.macros.protein.whole) g"), reasons: targets.proteinReasons)
                section("Fat", value: String(localized: "\(targets.macros.fat.whole) g"), reasons: targets.fatReasons)
                section("Carbs", value: String(localized: "\(targets.macros.carbs.whole) g"), reasons: targets.carbsReasons)
                Section { DisclaimerText().listRowBackground(Color.clear) }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle(Text("Your daily targets"))
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func section(_ title: LocalizedStringResource, value: String, reasons: [TargetReason]) -> some View {
        Section {
            ForEach(reasons.indices, id: \.self) { i in
                Text(ReasonText.target(reasons[i])).font(.callout)
            }
        } header: {
            HStack {
                Text(title)
                Spacer()
                Text(value).monospacedDigit()
            }
        }
    }
}
