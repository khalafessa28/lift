import Charts
import SwiftUI

/// Training in the Progress tab (SPEC phase 2 #4–5): hard sets per week and a year of training days.
struct TrainingProgressCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let _ = model.revision
        let workouts = model.workouts
        let records = workouts.finished().map(workouts.record(of:))
        let weeks = ProgressCharts.weeklySets(records, weeks: 8, endingOn: .now, calendar: model.calendar)
        let minimum = PlanValidator.minWeeklySets(model.training.profile().experience)
        GlassCard {
            Label("Training", systemImage: "figure.strengthtraining.traditional").font(.headline)
            if records.isEmpty {
                Text("Log a workout from the Training tab to see your sets per week here.")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                Text("Hard sets per week").font(.subheadline).foregroundStyle(.secondary)
                Chart(weeks, id: \.weekStart) { week in
                    BarMark(x: .value("Week", week.weekStart, unit: .weekOfYear), y: .value("Sets", week.sets))
                        .foregroundStyle(Theme.mint)
                        .cornerRadius(5)
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .weekOfYear, count: 2)) { _ in
                        AxisValueLabel(format: .dateTime.day().month(.abbreviated).locale(L10n.locale))
                    }
                }
                .frame(height: 140)
                .accessibilityLabel(Text("Hard sets per week"))
                Text("All muscles together; the plan aims for about \(minimum.text)–\(PlanValidator.maxWeeklySets.text) sets a week for each main muscle.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Divider().opacity(0.3)
            ActivityHeatmap()
        }
    }
}

/// Recent training days, GitHub-style: one column per week, newest at the trailing edge. Shows as many
/// weeks as fit the width (up to `weeks`), so nothing hides off-screen in either reading direction.
struct ActivityHeatmap: View {
    @Environment(AppModel.self) private var model
    var weeks = 53
    @State private var width: CGFloat = 0
    private let cell: CGFloat = 12
    private let gap: CGFloat = 3

    var body: some View {
        let _ = model.revision
        let calendar = model.calendar
        let fit = max(4, min(weeks, Int((width + gap) / (cell + gap))))
        let checkIns = model.training.allCheckIns().map(model.training.record(of:))
        let workouts = model.workouts.finished().map(\.startedAt)
        let levels = ProgressCharts.levels(checkIns: checkIns, workouts: workouts, calendar: calendar)
        let grid = ProgressCharts.activity(levels: levels, endingOn: .now, weeks: fit, calendar: calendar)
        let shown = grid.flatMap { $0 }.filter { !$0.isFuture && $0.level != .none }.count
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Last \(fit.text) weeks").font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                Text("Training days: \(shown.text)").font(.subheadline.monospacedDigit())
            }
            HStack(alignment: .top, spacing: gap) {
                ForEach(Array(grid.enumerated()), id: \.offset) { _, week in
                    VStack(spacing: gap) {
                        ForEach(week, id: \.date) { day in
                            RoundedRectangle(cornerRadius: 2.5)
                                .fill(color(day))
                                .frame(width: cell, height: cell)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(GeometryReader { geo in
                Color.clear.onAppear { width = geo.size.width }
                    .onChange(of: geo.size.width) { _, new in width = new }
            })
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Training days in the last \(fit.text) weeks: \(shown.text)"))
            HStack(spacing: 12) {
                legend(color: Theme.mint, text: "Workout logged")
                legend(color: Theme.mint.opacity(0.45), text: "Checked in")
            }
            .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func color(_ day: ActivityDay) -> Color {
        if day.isFuture { return .clear }
        switch day.level {
        case .logged: return Theme.mint
        case .checkedIn: return Theme.mint.opacity(0.45)
        case .none: return .white.opacity(0.07)
        }
    }

    private func legend(color: Color, text: LocalizedStringResource) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2.5).fill(color).frame(width: 10, height: 10)
            Text(text)
        }
    }
}
