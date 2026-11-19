import Foundation

/// What the watch face card shows for a day (SPEC phase 2W #7).
enum WatchGlance: Equatable, Sendable {
    /// A session today, not logged yet.
    case today(title: String, exercises: Int, minutes: Int?)
    /// Today's session is logged.
    case logged(title: String)
    /// No session today; the next one if the plan knows it.
    case rest(nextWeekday: Int?, nextTitle: String?)
    /// The plan doesn't reach this day (the phone hasn't been near for a week) or there is none.
    case unknown

    init(plan: WatchPlan?, on date: Date, calendar: Calendar = .current) {
        guard let plan, let day = plan.day(on: date, calendar: calendar) else {
            self = .unknown
            return
        }
        if let open = day.sessions.first(where: { !$0.logged }) {
            self = .today(title: open.title, exercises: open.exercises.count, minutes: open.minutes)
        } else if let done = day.sessions.first {
            self = .logged(title: done.title)
        } else {
            let next = plan.next(after: date, calendar: calendar)
            self = .rest(nextWeekday: next?.day.weekday, nextTitle: next?.session.title)
        }
    }

    /// When the card should be redrawn: the start of each following day the plan covers.
    static func refreshDates(plan: WatchPlan?, after date: Date, calendar: Calendar = .current) -> [Date] {
        let start = calendar.startOfDay(for: date)
        return (plan?.days ?? []).map(\.date).filter { $0 > start }
    }
}
