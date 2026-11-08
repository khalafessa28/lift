import Charts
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
            .navigationTitle(Text("My steps"))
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
