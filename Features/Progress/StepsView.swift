import Charts
import HealthKit
import SwiftUI

/// "My steps": today vs goal, extra steps from the coach, the last 7 days.
struct StepsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    /// False when shown as a tab.
    var showsDone = true
    @State private var connecting = false

    var body: some View {
        let snapshot = model.snapshot
        let profile = model.profile

        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if !profile.healthEnabled {
                        GlassCard {
                            Label("Connect Apple Health", systemImage: "heart.text.square").font(.headline)
                            Text("Your iPhone already counts your steps. Lift reads them from Health — nothing leaves your device.")
                                .font(.callout).foregroundStyle(.secondary)
                            Button {
                                connecting = true
                                Task { await model.connectHealth(); connecting = false }
                            } label: {
                                Text("Connect").frame(maxWidth: .infinity).padding(.vertical, 6)
                            }
                            .buttonStyle(GradientButtonStyle())
                            .disabled(connecting)
                        }
                    } else {
                        today(steps: snapshot.stepsToday ?? 0, goal: snapshot.stepGoal, plan: snapshot.compensation)
                        energyAndSleep
                        workouts
                        week(goal: snapshot.stepGoal)
                    }

                    GlassCard {
                        Stepper(value: Binding(get: { profile.stepGoal },
                                               set: { profile.stepGoal = $0; model.didChange() }),
                                in: 2000...30000, step: 500) {
                            LabeledContent("Daily goal", value: profile.stepGoal.text)
                        }
                        Pill(text: String(localized: "Streak: \(snapshot.streaks.steps.text) days"), symbol: "flame", tint: Theme.sky)
                    }
                }
                .padding(16)
            }
            .background(AssistantBackground())
            .navigationTitle(Text("Activity"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if showsDone {
                    ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                }
            }
            .task { await model.refresh() }
        }
    }

    private func today(steps: Int, goal: Int, plan: CompensationPlan?) -> some View {
        var extraTarget: Int?
        for action in plan?.actions ?? [] {
            if case let .extraSteps(_, total, _) = action { extraTarget = total }
        }
        let shownGoal = extraTarget ?? goal
        return GlassCard {
            HStack(spacing: 20) {
                ZStack {
                    Circle().stroke(.white.opacity(0.08), lineWidth: 14)
                    Circle()
                        .trim(from: 0, to: shownGoal > 0 ? min(1, Double(steps) / Double(shownGoal)) : 0)
                        .stroke(AngularGradient(colors: Theme.ring, center: .center),
                                style: StrokeStyle(lineWidth: 14, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .environment(\.layoutDirection, .leftToRight)  // rings start at 12 o'clock in RTL too
                    Image(systemName: "figure.walk").font(.title).foregroundStyle(Theme.sky)
                }
                .frame(width: 110, height: 110)
                VStack(alignment: .leading, spacing: 6) {
                    Text(steps.text).font(.largeTitle.weight(.semibold).monospacedDigit())
                    Text("of \(shownGoal.text) steps").font(.callout).foregroundStyle(.secondary)
                    if steps < shownGoal {
                        Text("\((shownGoal - steps).text) to go").font(.callout).foregroundStyle(Theme.aqua)
                    } else {
                        Text("Goal reached").font(.callout).foregroundStyle(Theme.mint)
                    }
                }
            }
            if extraTarget != nil {
                Text("Today's goal includes extra steps to balance the calories over target.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    /// Active energy today and last night's sleep (SPEC §16).
    private var energyAndSleep: some View {
        let today = model.calendar.startOfDay(for: .now)
        let active = model.activeEnergyByDay[today] ?? 0
        return HStack(spacing: 12) {
            GlassCard(padding: 14) {
                Label("Active calories", systemImage: "flame").font(.caption).foregroundStyle(.secondary)
                Text("\(active.whole) kcal").font(.title3.weight(.semibold).monospacedDigit())
            }
            GlassCard(padding: 14) {
                Label("Sleep", systemImage: "bed.double").font(.caption).foregroundStyle(.secondary)
                if let sleep = model.sleepLastNight, sleep > 0 {
                    Text(Duration.seconds(sleep).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated).locale(L10n.locale)))
                        .font(.title3.weight(.semibold).monospacedDigit())
                } else {
                    Text("—").font(.title3.weight(.semibold))
                }
            }
        }
    }

    /// Workouts any app (Apple Watch, GymNation, …) saved to Health today.
    @ViewBuilder
    private var workouts: some View {
        GlassCard {
            Label("Today's workouts", systemImage: "dumbbell").font(.headline)
            if model.workoutsToday.isEmpty {
                Text("Workouts saved to Health by your watch or gym app (like GymNation) appear here and count toward today's burn.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(model.workoutsToday) { w in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(WorkoutText.name(w.activity)).font(.subheadline.weight(.semibold))
                        Text("\(w.source) · \(Duration.seconds(w.duration).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated).locale(L10n.locale)))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let kcal = w.kcal {
                        Text("\(kcal.whole) kcal").font(.subheadline.monospacedDigit()).foregroundStyle(Theme.frost)
                    }
                }
            }
        }
    }

    private func week(goal: Int) -> some View {
        let calendar = model.calendar
        let days: [(Date, Int)] = (0..<7).reversed().compactMap { offset in
            guard let d = calendar.date(byAdding: .day, value: -offset, to: calendar.startOfDay(for: .now)) else { return nil }
            return (d, model.dailySteps[d] ?? 0)
        }
        return GlassCard {
            Text("Last 7 days").font(.headline)
            Chart {
                ForEach(days, id: \.0) { day, steps in
                    BarMark(x: .value("Day", day, unit: .day), y: .value("Steps", steps))
                        .foregroundStyle(steps >= goal ? Theme.mint : Theme.sky.opacity(0.7))
                        .cornerRadius(6)
                }
                RuleMark(y: .value("Goal", goal))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
            .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in
                AxisValueLabel(format: .dateTime.weekday(.narrow).locale(L10n.locale))
            } }
            .frame(height: 150)
        }
    }
}

enum WorkoutText {
    static func name(_ raw: UInt) -> String {
        switch HKWorkoutActivityType(rawValue: raw) {
        case .traditionalStrengthTraining: String(localized: "Strength training")
        case .functionalStrengthTraining: String(localized: "Functional training")
        case .highIntensityIntervalTraining: String(localized: "HIIT")
        case .walking: String(localized: "Walking")
        case .running: String(localized: "Running")
        case .cycling: String(localized: "Cycling")
        case .elliptical: String(localized: "Elliptical")
        case .rowing: String(localized: "Rowing")
        case .swimming: String(localized: "Swimming")
        case .crossTraining: String(localized: "Cross training")
        case .coreTraining: String(localized: "Core training")
        case .flexibility, .yoga: String(localized: "Flexibility")
        default: String(localized: "Workout")
        }
    }
}
