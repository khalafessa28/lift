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
                        Text("Today counts once at least half your target is logged, or once you confirm it.")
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

/// Whether the logs match the weight trend (SPEC §15.3), or what data is still needed.
struct CalibrationLine: View {
    var status: CalibrationStatus?

    var body: some View {
        switch status {
        case .calibrated(let r):
            Label {
                switch r.loggingCheck {
                case .under(let percent):
                    Text("Your logs come to about \(percent.text)% of what your weight trend implies — portions are probably logged smaller than they are")
                case .over(let percent):
                    Text("Your logs come to about \(percent.text)% of what your weight trend implies — portions are probably logged larger than they are")
                case .matches:
                    Text("Your logs match your weight trend")
                }
            } icon: {
                Image(systemName: r.loggingCheck == .matches ? "checkmark.seal" : "exclamationmark.triangle")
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

/// Weekly and monthly commitment (SPEC §15.2): the last four weeks and the last 30 days, each judged on
/// the average of complete days — one heavy day doesn't break a week.
struct AdherenceCard: View {
    var snapshot: CoachSnapshot

    var body: some View {
        if let targets = snapshot.targets, !snapshot.recentWeeks.isEmpty {
            let planned = targets.plannedDailyDeficit
            GlassCard {
                Label { Text("Commitment") } icon: { Image(systemName: "calendar.badge.checkmark") }
                    .font(.headline)
                ForEach(Array(snapshot.recentWeeks.enumerated().reversed()), id: \.element.weekStart) { index, week in
                    let isCurrent = index == snapshot.recentWeeks.count - 1
                    row(title: isCurrent ? String(localized: "This week")
                                         : String(localized: "Week of \(week.weekStart.formatted(.dateTime.day().month().locale(L10n.locale)))"),
                        average: week.averageDaily, days: week.countedDays, planned: planned,
                        verdict: Adherence.verdict(averageDaily: week.averageDaily, plannedDailyDeficit: planned,
                                                   countedDays: week.countedDays))
                }
                if let month = snapshot.month {
                    Divider().overlay(.white.opacity(0.1))
                    row(title: String(localized: "Last \(30.text) days"), average: month.averageDaily, days: month.countedDays,
                        planned: planned,
                        verdict: Adherence.verdict(averageDaily: month.averageDaily, plannedDailyDeficit: planned,
                                                   countedDays: month.countedDays, minimumDays: Adherence.minimumMonthDays))
                    if month.countedDays > 0, snapshot.goal != .maintain {
                        Text("≈ \(month.expectedKgChange.signed(2)) kg from the logged balance")
                            .font(.footnote).foregroundStyle(Theme.frost)
                    }
                }
                if beyondPlanAnywhere(planned: planned) {
                    Text(snapshot.goal == .muscleGain
                         ? "More surplus than planned — the extra tends to go to fat."
                         : "Faster than planned — keep protein high to protect muscle.")
                        .font(.footnote).foregroundStyle(Theme.amber)
                }
                Text("Judged on the average of complete days, so one heavy day doesn't break the week.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// Deficits read positive for loss, surpluses positive for gain.
    private var sign: Double { snapshot.goal == .muscleGain ? -1 : 1 }

    private func beyondPlanAnywhere(planned: Double) -> Bool {
        let week = snapshot.recentWeeks.last
        return Adherence.verdict(averageDaily: week?.averageDaily, plannedDailyDeficit: planned,
                                 countedDays: week?.countedDays ?? 0) == .beyondPlan
            || Adherence.verdict(averageDaily: snapshot.month?.averageDaily, plannedDailyDeficit: planned,
                                 countedDays: snapshot.month?.countedDays ?? 0,
                                 minimumDays: Adherence.minimumMonthDays) == .beyondPlan
    }

    @ViewBuilder
    private func row(title: String, average: Double?, days: Int, planned: Double, verdict: AdherenceVerdict) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.subheadline.weight(.semibold))
                Spacer()
                Pill(text: AdherenceText.title(verdict), symbol: AdherenceText.symbol(verdict),
                     tint: AdherenceText.tint(verdict))
            }
            if let average {
                if snapshot.goal == .maintain {
                    Text("\(average.signed(0)) kcal a day · days counted: \(days.text)")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                } else {
                    let done = average * sign
                    let goal = abs(planned)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(0.08))
                            Capsule().fill(AdherenceText.tint(verdict).opacity(0.85))
                                .frame(width: max(6, geo.size.width / 1.5 * min(1.5, max(0, goal > 0 ? done / goal : 0))))
                            // The plan line, at two thirds of the bar (the bar runs to 150%).
                            Rectangle().fill(.white.opacity(0.7))
                                .frame(width: 2)
                                .padding(.leading, geo.size.width / 1.5 - 1)
                        }
                    }
                    .frame(height: 8)
                    Text("\(done < 0 ? done.signed(0) : done.whole) of \(goal.whole) kcal a day · days counted: \(days.text)")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            } else {
                Text("No complete days yet").font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
