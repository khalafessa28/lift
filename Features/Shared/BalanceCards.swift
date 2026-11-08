import SwiftUI

/// This week's deficit (or surplus) against the plan, plus the cumulative total — SPEC §15.2.
struct WeekBudgetCard: View {
    var snapshot: CoachSnapshot
    var onTap: () -> Void = {}

    var body: some View {
        if let week = snapshot.week, let targets = snapshot.targets {
            Button(action: onTap) {
                GlassCard {
                    HStack {
                        Label { Text(title) } icon: { Image(systemName: "chart.bar.xaxis") }
                            .font(.headline)
                        Spacer()
                        Image(systemName: "chevron.forward").font(.footnote).foregroundStyle(.secondary)
                    }
                    content(week: week, targets: targets)
                    if let cumulative = snapshot.cumulative, cumulative.countedDays > 0, snapshot.goal != .maintain {
                        Text("Since \(cumulative.since.formatted(.dateTime.day().month().locale(L10n.locale))): \(cumulative.delta.whole) kcal ≈ \(cumulative.expectedKgChange.signed(2)) kg")
                            .font(.footnote).foregroundStyle(Theme.frost)
                    }
                    if !snapshot.dayComplete {
                        Text(snapshot.pattern.isTwoMeals ? "Today counts once both meals are logged."
                                                         : "Today counts once all meals are logged.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    CalibrationLine(status: snapshot.calibration)
                }
            }
            .buttonStyle(.plain)
        }
    }

    private var title: LocalizedStringResource {
        switch snapshot.goal {
        case .muscleGain: "Surplus this week"
        case .maintain: "Balance this week"
        case .fatLoss, .recomposition: "Deficit this week"
        }
    }

    @ViewBuilder
    private func content(week: WeekBalance, targets: NutritionTargets) -> some View {
        if snapshot.goal == .maintain {
            Text("\(week.actual.signed(0)) kcal over \(week.countedDays.text) complete days")
                .font(.title3.weight(.semibold).monospacedDigit())
            Text("Close to zero means your weight holds.").font(.footnote).foregroundStyle(.secondary)
        } else {
            let sign: Double = snapshot.goal == .muscleGain ? -1 : 1
            let done = max(0, week.actual * sign)
            let planned = abs(week.planned)
            HStack(alignment: .firstTextBaseline) {
                Text(done.whole).font(.title2.weight(.semibold).monospacedDigit())
                Text("of \(planned.whole) kcal").font(.subheadline).foregroundStyle(.secondary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.08))
                    Capsule().fill(Theme.buttonGradient)
                        .frame(width: max(10, geo.size.width * min(1, planned > 0 ? done / planned : 0)))
                }
            }
            .frame(height: 10)
            if let perDay = week.perDayToStayOnPlan, perDay * sign > 0 {
                Text("About \((perDay * sign).whole) kcal a day for the rest of the week keeps you on plan.")
                    .font(.footnote).foregroundStyle(.secondary)
            } else if done >= planned, planned > 0 {
                Text("This week's plan is reached.").font(.footnote).foregroundStyle(Theme.mint)
            }
        }
    }
}

/// "Calibrated from your weigh-ins…" or what is still needed.
struct CalibrationLine: View {
    var status: CalibrationStatus?

    var body: some View {
        switch status {
        case .calibrated(let r):
            Label {
                Text("Calibrated from your weigh-ins: logs ≈ \(Int((r.factor * 100).rounded()).text)% of the formula")
            } icon: {
                Image(systemName: "scope")
            }
            .font(.caption).foregroundStyle(.secondary)
        case .needsData(let weighIns, let days):
            Label {
                if weighIns > 0, days > 0 {
                    Text("Calibrating: \(weighIns.text) more weigh-ins and \(days.text) more complete days")
                } else if weighIns > 0 {
                    Text("Calibrating: \(weighIns.text) more weigh-ins over two weeks")
                } else {
                    Text("Calibrating: \(days.text) more complete days")
                }
            } icon: {
                Image(systemName: "hourglass")
            }
            .font(.caption).foregroundStyle(.secondary)
        case nil:
            EmptyView()
        }
    }
}

/// Goal summary for the progress screen: plan, cumulative balance, target date, calibration.
struct GoalProgressCard: View {
    var snapshot: CoachSnapshot
    var targetWeightKg: Double?
    var unit: WeightUnit

    var body: some View {
        if let targets = snapshot.targets {
            GlassCard {
                Label { Text(snapshot.goal.title) } icon: { Image(systemName: snapshot.goal.symbol) }
                    .font(.headline).foregroundStyle(Theme.frost)
                if snapshot.goal != .maintain {
                    Text("Plan: \(unit.fromKg(targets.weeklyChangeKg).signed(2)) \(String(localized: unit.title)) a week")
                        .font(.title3.weight(.semibold))
                }
                if let c = snapshot.cumulative, c.countedDays > 0 {
                    Text("Cumulative since \(c.since.formatted(.dateTime.day().month().locale(L10n.locale))): \(c.delta.whole) kcal over \(c.countedDays.text) complete days ≈ \(unit.fromKg(c.expectedKgChange).signed(2)) \(String(localized: unit.title))")
                        .font(.callout)
                }
                if let target = targetWeightKg, let date = snapshot.targetDate {
                    Text("\(unit.fromKg(target).decimals(1)) \(String(localized: unit.title)) around \(date.formatted(.dateTime.day().month(.wide).year().locale(L10n.locale)))")
                        .font(.callout).foregroundStyle(Theme.mint)
                }
                CalibrationLine(status: snapshot.calibration)
            }
        }
    }
}
