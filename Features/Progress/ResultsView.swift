import Charts
import SwiftUI

/// "My results": expected change, each value per day vs target (calories, protein, carbs, fat alike),
/// weight trend, patterns and streaks.
struct ResultsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    /// False when shown as a tab.
    var showsDone = true
    @State private var days = 7
    @State private var showWeight = false
    @State private var chartValue: Nutrient = .calories

    var body: some View {
        let _ = model.revision
        let snapshot = model.snapshot
        let repo = model.repository
        let calendar = model.calendar
        let yesterday = calendar.date(byAdding: .day, value: -1, to: .now) ?? .now
        let records = repo.dayRecords(days: days, endingOn: yesterday)
        let target = snapshot.targets?.macros
        let unit = model.profile.weightUnit
        let since = calendar.date(byAdding: .day, value: -max(days, 30), to: .now)
        let weights = repo.weights(since: since)

        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Picker("Period", selection: $days) {
                        Text("7 days").tag(7)
                        Text("30 days").tag(30)
                    }
                    .pickerStyle(.segmented)

                    GoalProgressCard(snapshot: snapshot, targetWeightKg: model.profile.targetWeightKg, unit: unit)
                    WeekBudgetCard(snapshot: snapshot)
                    AdherenceCard(snapshot: snapshot)
                    expected(snapshot: snapshot, unit: unit)

                    if let target {
                        let summary = PeriodAnalyzer.summarize(days: records, target: target, calendar: calendar)
                        GlassCard {
                            Label("What the log shows", systemImage: "sparkles").font(.headline).foregroundStyle(Theme.mint)
                            ForEach(summary.insights.indices, id: \.self) { i in
                                Text(ReasonText.insight(summary.insights[i])).font(.callout)
                            }
                        }
                        if !records.isEmpty { dailyChart(records: records, target: target) }
                    }

                    weightCard(weights: weights, unit: unit)
                    streaks(snapshot.streaks)
                }
                .padding(16)
            }
            .background(AssistantBackground())
            .navigationTitle(Text("My results"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if showsDone {
                    ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                }
            }
            .sheet(isPresented: $showWeight) { WeightView().presentationDetents([.medium]) }
        }
    }

    @ViewBuilder
    private func expected(snapshot: CoachSnapshot, unit: WeightUnit) -> some View {
        GlassCard {
            Text("Expected weekly change").font(.subheadline).foregroundStyle(.secondary)
            if let range = snapshot.expectedWeeklyChangeKg {
                Text("\(unit.fromKg(range.lowerBound).signed()) to \(unit.fromKg(range.upperBound).signed()) \(String(localized: unit.title))")
                    .font(.title.weight(.semibold).monospacedDigit())
            } else {
                Text("Log at least 3 days to see your expected change.").font(.callout)
            }
            if let slope = snapshot.observedWeeklyChangeKg {
                Text("Your weigh-ins: \(unit.fromKg(slope).signed()) \(String(localized: unit.title)) a week")
                    .font(.callout).foregroundStyle(Theme.aqua)
            }
            if model.profile.goal == .recomposition {
                Text("With recomposition the scale can move slowly while fat drops and muscle grows — waist and strength tell the real story.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    /// One chart, with a picker for the value: every value gets the same view and the same ±10 % band.
    private func dailyChart(records: [DayRecord], target: Macros) -> some View {
        let n = chartValue
        let goal = n.value(target)
        return GlassCard {
            Text("Per day").font(.headline)
            Picker("Value", selection: $chartValue) {
                ForEach(Nutrient.allCases, id: \.self) { Text(ReasonText.name($0)).tag($0) }
            }
            .pickerStyle(.segmented)
            Chart {
                ForEach(records, id: \.date) { r in
                    let value = n.value(r.eaten)
                    let inBand = goal > 0 && abs(value / goal - 1) <= DayAchievement.balancedBand + 1e-9
                    BarMark(x: .value("Day", r.date, unit: .day), y: .value("Amount", value))
                        .foregroundStyle(inBand ? Self.color(n) : Theme.amber)
                        .cornerRadius(6)
                }
                RuleMark(y: .value("Target", goal))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .annotation(position: .top, alignment: .leading) {
                        Text("Target \(ReasonText.amount(goal, n))").font(.caption2).foregroundStyle(.secondary)
                    }
            }
            .chartXAxis { AxisMarks(values: .stride(by: .day, count: days > 7 ? 7 : 1)) { _ in
                AxisValueLabel(format: .dateTime.weekday(.narrow).locale(L10n.locale))
            } }
            .frame(height: 160)
            .animation(.smooth, value: n)
            Text("Amber: more than 10 % off the target.").font(.caption).foregroundStyle(.secondary)
        }
    }

    private static func color(_ n: Nutrient) -> Color {
        switch n {
        case .calories: Theme.calories
        case .protein: Theme.protein
        case .carbs: Theme.carbs
        case .fat: Theme.fat
        }
    }

    private func weightCard(weights: [BodyWeight], unit: WeightUnit) -> some View {
        GlassCard {
            HStack {
                Text("Weight").font(.headline)
                Spacer()
                Button { showWeight = true } label: { Label("Log", systemImage: "plus") }
                    .buttonStyle(.glass)
            }
            if weights.count >= 2 {
                Chart(weights, id: \.date) { w in
                    LineMark(x: .value("Day", w.date), y: .value("Weight", unit.fromKg(w.kg)))
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(Theme.sky)
                    PointMark(x: .value("Day", w.date), y: .value("Weight", unit.fromKg(w.kg)))
                        .foregroundStyle(Theme.sky)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 150)
            } else if let w = weights.last {
                Text("\(unit.fromKg(w.kg).decimals(1)) \(String(localized: unit.title))").font(.title2.weight(.semibold))
            } else {
                Text("No weigh-ins yet.").font(.callout).foregroundStyle(.secondary)
            }
            if let waist = model.repository.measurements().last {
                Text("Waist: \(waist.waistCm.decimals(1)) cm").font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private func streaks(_ s: StreakSummary) -> some View {
        GlassCard {
            Text("Streaks").font(.headline)
            FlowLayout(spacing: 8) {
                Pill(text: String(localized: "Balanced: \(s.balanced.text) days"), symbol: "equal.circle", tint: Theme.mint)
                Pill(text: String(localized: "Steps: \(s.steps.text) days"), symbol: "figure.walk", tint: Theme.sky)
                Pill(text: String(localized: "Logged: \(s.logged.text) days"), symbol: "checkmark.circle", tint: Theme.aqua)
            }
        }
    }
}
