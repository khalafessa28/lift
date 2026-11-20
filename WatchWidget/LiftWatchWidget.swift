import SwiftUI
import WidgetKit

/// Today's session or the next one on the watch face and in the Smart Stack (SPEC phase 2W #7).
/// Reads the plan the watch app keeps in the shared app group; it never talks to the phone itself.
@main
struct LiftWatchWidgets: WidgetBundle {
    var body: some Widget {
        TodayWorkoutWidget()
    }
}

struct TodayWorkoutWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: SharedPlan.widgetKind, provider: GlanceProvider()) { entry in
            GlanceView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName(Text("Today's workout"))
        .description(Text("Today's session or the next one."))
        .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryInline, .accessoryCorner])
    }
}

struct GlanceEntry: TimelineEntry {
    var date: Date
    var glance: WatchGlance
}

struct GlanceProvider: TimelineProvider {
    func placeholder(in context: Context) -> GlanceEntry {
        GlanceEntry(date: .now, glance: .today(title: "Full body A", exercises: 5, minutes: 50))
    }

    func getSnapshot(in context: Context, completion: @escaping (GlanceEntry) -> Void) {
        let plan = SharedPlan.read()
        completion(context.isPreview && plan == nil ? placeholder(in: context)
                   : GlanceEntry(date: .now, glance: WatchGlance(plan: plan, on: .now)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<GlanceEntry>) -> Void) {
        let plan = SharedPlan.read()
        let now = Date.now
        let entries = [GlanceEntry(date: now, glance: WatchGlance(plan: plan, on: now))]
            + WatchGlance.refreshDates(plan: plan, after: now).map { GlanceEntry(date: $0, glance: WatchGlance(plan: plan, on: $0)) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

struct GlanceView: View {
    @Environment(\.widgetFamily) private var family
    var entry: GlanceEntry

    var body: some View {
        switch family {
        case .accessoryCircular:
            VStack(spacing: 0) {
                Image(systemName: symbol).font(.title3)
                Text(short).font(.caption2).lineLimit(1).minimumScaleFactor(0.6)
            }
            .widgetAccentable()
        case .accessoryInline:
            Label(inline, systemImage: symbol)
        case .accessoryCorner:
            Image(systemName: symbol).font(.title3)
                .widgetLabel { Text(inline) }
        default:
            rectangular
        }
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            switch entry.glance {
            case .today(let title, let exercises, let minutes):
                Label("Today", systemImage: symbol).font(.caption2).foregroundStyle(.secondary).widgetAccentable()
                Text(title).font(.headline).lineLimit(1)
                Text(minutes.map { String(localized: "\(exercises.formatted()) exercises · \($0.formatted()) min") }
                     ?? String(localized: "\(exercises.formatted()) exercises"))
                    .font(.caption2).foregroundStyle(.secondary)
            case .logged(let title):
                Label("Workout logged", systemImage: symbol).font(.caption2).foregroundStyle(.secondary).widgetAccentable()
                Text(title).font(.headline).lineLimit(1)
            case .rest(let weekday, let title):
                Label("Rest day", systemImage: symbol).font(.headline).widgetAccentable()
                if let weekday, let title {
                    Text("Next: \(weekdayName(weekday)) — \(title)").font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                }
            case .unknown:
                Label { Text(verbatim: "Lift") } icon: { Image(systemName: symbol) }.font(.headline).widgetAccentable()
                Text("Open Lift on your iPhone to update the plan.").font(.caption2).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var symbol: String {
        switch entry.glance {
        case .today: "dumbbell.fill"
        case .logged: "checkmark.seal.fill"
        case .rest: "moon.zzz.fill"
        case .unknown: "dumbbell"
        }
    }

    private var short: String {
        switch entry.glance {
        case .today: String(localized: "Today")
        case .logged: "✓"
        case .rest(let weekday, _): weekday.map { Calendar.current.veryShortStandaloneWeekdaySymbols[($0 - 1 + 7) % 7] } ?? "–"
        case .unknown: "–"
        }
    }

    private var inline: String {
        switch entry.glance {
        case .today(let title, _, _): title
        case .logged(let title): "✓ \(title)"
        case .rest(let weekday, let title):
            if let weekday, let title { String(localized: "Next: \(weekdayName(weekday)) — \(title)") } else { String(localized: "Rest day") }
        case .unknown: "Lift"
        }
    }

    private func weekdayName(_ weekday: Int) -> String {
        Calendar.current.shortStandaloneWeekdaySymbols[(weekday - 1 + 7) % 7]
    }
}
