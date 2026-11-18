import Charts
import SwiftUI

/// An exercise's strength over time (SPEC §6, phase 2 #3): best estimated one-rep max per session,
/// the heaviest weight, and a line once there are two sessions.
struct StrengthCard: View {
    @Environment(AppModel.self) private var model
    var exerciseId: String

    var body: some View {
        let _ = model.revision
        let points = Strength.series(model.workouts.sessions(for: exerciseId))
        let unit = model.profile.weightUnit
        if let best = points.map(\.estimatedMax).max(), let heaviest = points.map(\.heaviest).max() {
            GlassCard {
                Label("Your strength", systemImage: "chart.line.uptrend.xyaxis").font(.headline)
                HStack(spacing: 12) {
                    stat(title: "Estimated max", value: best, unit: unit)
                    stat(title: "Heaviest", value: heaviest, unit: unit)
                }
                if points.count >= 2 {
                    Chart(Array(points.enumerated()), id: \.offset) { _, point in
                        LineMark(x: .value("Date", point.date), y: .value("Estimated max", unit.fromKg(point.estimatedMax)))
                            .interpolationMethod(.monotone)
                            .foregroundStyle(Theme.mint)
                        PointMark(x: .value("Date", point.date), y: .value("Estimated max", unit.fromKg(point.estimatedMax)))
                            .foregroundStyle(Theme.mint)
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .frame(height: 160)
                    .accessibilityLabel(Text("Estimated max over time"))
                }
                Text("Estimated max: the most you could lift once, worked out from your best set (weight × reps, up to 12 reps). A guide for progress, not a target to test.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func stat(title: LocalizedStringResource, value: Double, unit: WeightUnit) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text("\(unit.fromKg(value).decimals(1)) \(String(localized: unit.title))")
                .font(.title3.weight(.semibold).monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
