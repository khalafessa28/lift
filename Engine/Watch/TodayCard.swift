import Foundation

/// What the iPhone's "Today's workout" widget shows (SPEC phase 3 #3): the watch face's glance for the day,
/// plus the exercises of the session it names and, once today's session is logged, the next one.
struct TodayCard: Equatable, Sendable {
    var glance: WatchGlance
    /// The kind of the session the card names (today's, or the next one on a rest day).
    var kind: PlanDayKind?
    /// Exercise names of that session, in plan order; empty for cardio, a class or a logged session.
    var exercises: [String] = []
    /// After today's session is logged: the next session, so the card still looks ahead.
    var nextWeekday: Int?
    var nextTitle: String?

    init(plan: WatchPlan?, on date: Date, calendar: Calendar = .current) {
        glance = WatchGlance(plan: plan, on: date, calendar: calendar)
        guard let plan, let day = plan.day(on: date, calendar: calendar) else { return }
        switch glance {
        case .today:
            let session = day.sessions.first { !$0.logged }
            kind = session?.kind
            exercises = session?.exercises.map(\.name) ?? []
        case .logged:
            kind = day.sessions.first?.kind
            let next = plan.next(after: date, calendar: calendar)
            nextWeekday = next?.day.weekday
            nextTitle = next?.session.title
        case .rest:
            let next = plan.next(after: date, calendar: calendar)?.session
            kind = next?.kind
            exercises = next?.exercises.map(\.name) ?? []
        case .unknown:
            break
        }
    }
}
