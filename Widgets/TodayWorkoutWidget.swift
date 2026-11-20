import SwiftUI
import WidgetKit

/// Today's session or the next one, on the Home Screen and the lock screen (SPEC phase 3 #3). Reads the plan
/// the app keeps in the shared app group; it is redrawn when the plan changes and at each midnight it covers.
struct TodayWorkoutWidget: Widget {
    static let mint = Color(red: 0.42, green: 0.93, blue: 0.78)

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: SharedPlan.widgetKind, provider: TodayProvider()) { entry in
            TodayWorkoutView(card: entry.card)
                .containerBackground(for: .widget) {
                    LinearGradient(colors: [Color(red: 0.07, green: 0.11, blue: 0.13), .black],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                }
        }
        .configurationDisplayName(Text("Today's workout"))
        .description(Text("Today's session or the next one."))
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

struct TodayEntry: TimelineEntry {
    var date: Date
    var card: TodayCard
}

struct TodayProvider: TimelineProvider {
    /// What the widget gallery shows before the app has written a plan.
    static var sample: WatchPlan {
        let start = Calendar.current.startOfDay(for: .now)
        func exercise(_ name: String) -> WatchPlan.Exercise {
            .init(name: name, entry: LoggedEntry(exerciseId: name, plannedSets: 3, plannedRepsMin: 8, plannedReps: 12,
                                                 plannedRestSeconds: 90), best: nil)
        }
        let names = [String(localized: "Squat"), String(localized: "Bench press"), String(localized: "Barbell row"),
                     String(localized: "Overhead press"), String(localized: "Plank")]
        let session = WatchPlan.Session(planDayId: "sample", kind: .gym, title: String(localized: "Full body A"),
                                        minutes: 50, exercises: names.map(exercise))
        return WatchPlan(createdAt: start, days: [.init(date: start, weekday: Calendar.current.component(.weekday, from: start),
                                                        sessions: [session])])
    }

    func placeholder(in context: Context) -> TodayEntry {
        TodayEntry(date: .now, card: TodayCard(plan: Self.sample, on: .now))
    }

    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
        let plan = SharedPlan.read()
        completion(TodayEntry(date: .now, card: TodayCard(plan: context.isPreview && plan == nil ? Self.sample : plan, on: .now)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        let plan = SharedPlan.read()
        let now = Date.now
        let dates = [now] + WatchGlance.refreshDates(plan: plan, after: now)
        completion(Timeline(entries: dates.map { TodayEntry(date: $0, card: TodayCard(plan: plan, on: $0)) }, policy: .atEnd))
    }
}

struct TodayWorkoutView: View {
    @Environment(\.widgetFamily) private var family
    var card: TodayCard

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: symbol).font(.title3)
                    Text(short).font(.caption2).lineLimit(1).minimumScaleFactor(0.6)
                }
            }
            .widgetAccentable()
        case .accessoryInline:
            Label(inline, systemImage: symbol)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                header.font(.caption2).widgetAccentable()
                Text(verbatim: headline).font(.headline).lineLimit(1)
                detail.font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .systemMedium:
            HStack(alignment: .center, spacing: 14) {
                summary(title: .title3.weight(.semibold)).frame(maxWidth: .infinity, alignment: .leading)
                if !card.exercises.isEmpty {
                    exerciseList(limit: 4).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxHeight: .infinity)
        default:
            VStack(alignment: .leading, spacing: 6) {
                summary(title: .headline)
                Spacer(minLength: 0)
                if !card.exercises.isEmpty { exerciseList(limit: 2) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    // MARK: Parts

    private func summary(title: Font) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            header.font(.caption.weight(.semibold)).foregroundStyle(TodayWorkoutWidget.mint)
            Text(verbatim: headline).font(title).foregroundStyle(.white).lineLimit(2)
            detail.font(.caption).foregroundStyle(.white.opacity(0.7)).lineLimit(2)
        }
    }

    private func exerciseList(limit: Int) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(card.exercises.prefix(limit).enumerated()), id: \.offset) { _, name in
                HStack(spacing: 6) {
                    Circle().fill(TodayWorkoutWidget.mint).frame(width: 5, height: 5)
                    Text(verbatim: name).font(.footnote).foregroundStyle(.white.opacity(0.9)).lineLimit(1)
                }
            }
            if card.exercises.count > limit {
                Text("+\((card.exercises.count - limit).formatted()) more").font(.caption2).foregroundStyle(.white.opacity(0.6))
            }
        }
    }

    private var header: some View {
        switch card.glance {
        case .today: Label("Today", systemImage: symbol)
        case .logged: Label("Workout logged", systemImage: symbol)
        case .rest: Label("Rest day", systemImage: symbol)
        case .unknown: Label { Text(verbatim: "Lift") } icon: { Image(systemName: symbol) }
        }
    }

    /// The session's name: today's, the logged one, or the next one on a rest day.
    private var headline: String {
        switch card.glance {
        case .today(let title, _, _), .logged(let title): title
        case .rest(_, let title): title ?? String(localized: "No session planned")
        case .unknown: String(localized: "Today's workout")
        }
    }

    private var detail: Text {
        switch card.glance {
        case .today(_, let exercises, let minutes):
            return amount(exercises: exercises, minutes: minutes)
        case .logged:
            if let weekday = card.nextWeekday, let title = card.nextTitle {
                return Text("Next: \(weekdayName(weekday)) — \(title)")
            }
            return Text("Nice work.")
        case .rest(let weekday, let title):
            if let weekday, title != nil { return Text("Next session: \(weekdayName(weekday))") }
            return Text("Enjoy the rest.")
        case .unknown:
            return Text("Open Lift to set up a plan.")
        }
    }

    private func amount(exercises: Int, minutes: Int?) -> Text {
        switch (exercises, minutes) {
        case (0, let minutes?): Text("\(minutes.formatted()) min")
        case (let count, let minutes?): Text("\(count.formatted()) exercises · \(minutes.formatted()) min")
        default: Text("\(exercises.formatted()) exercises")
        }
    }

    private var symbol: String {
        switch card.glance {
        case .today: card.kind == .cardio ? "figure.run" : card.kind == .class ? "figure.mixed.cardio" : "dumbbell.fill"
        case .logged: "checkmark.seal.fill"
        case .rest: "moon.zzz.fill"
        case .unknown: "dumbbell"
        }
    }

    private var short: String {
        switch card.glance {
        case .today: String(localized: "Today")
        case .logged: "✓"
        case .rest(let weekday, _): weekday.map { Calendar.current.veryShortStandaloneWeekdaySymbols[($0 - 1 + 7) % 7] } ?? "–"
        case .unknown: "–"
        }
    }

    private var inline: String {
        switch card.glance {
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
