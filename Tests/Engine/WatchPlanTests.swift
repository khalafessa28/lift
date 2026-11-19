import Foundation
import Testing
@testable import Lift

@Suite("Watch plan and session builder — SPEC phase 2W #1")
struct WatchPlanTests {
    let catalog = TrainingCatalog(exercises: [
        "Barbell_Squat": .init(primary: [.quadriceps], secondary: [.glutes], isCompound: true),
        "Leg_Press": .init(primary: [.quadriceps], secondary: [], isCompound: true),
        "Pushups": .init(primary: [.chest], secondary: [], isCompound: true, isBodyweight: true),
    ])

    func done(_ weight: Double?, _ reps: [Int]) -> LoggedEntry {
        LoggedEntry(exerciseId: "Barbell_Squat", plannedSets: 3, plannedRepsMin: 8, plannedReps: 12, plannedRestSeconds: 120,
                    sets: reps.map { LoggedSet(kind: .working, weight: weight, reps: $0, done: true) })
    }

    @Test func entriesFollowTheEngineAndWarmUpOnlyTheFirstCompoundOfAGroup() {
        let items = [
            PlannedExercise(exerciseId: "Barbell_Squat", sets: 3, repsMin: 8, reps: 12, restSeconds: 120, supersetGroup: nil),
            PlannedExercise(exerciseId: "Leg_Press", sets: 2, repsMin: 10, reps: 15, restSeconds: 90, supersetGroup: 1),
        ]
        let entries = SessionBuilder.entries(for: items, catalog: catalog) { id in
            id == "Barbell_Squat" ? [done(60, [10, 9, 8])] : []
        }
        #expect(entries.map(\.exerciseId) == ["Barbell_Squat", "Leg_Press"])
        let squat = entries[0]
        #expect(squat.sets.map(\.kind) == [.warmup, .warmup, .working, .working, .working])
        #expect(squat.workingSets.map(\.reps) == [11, 10, 9])
        #expect(squat.workingSets.allSatisfy { $0.weight == 60 && !$0.done })
        // The leg press trains the same group: no warm-up, and first time means open weight at the bottom.
        let press = entries[1]
        #expect(press.sets.map(\.kind) == [.working, .working])
        #expect(press.sets.allSatisfy { $0.weight == nil && $0.reps == 10 })
        #expect((press.plannedSets, press.plannedRepsMin, press.plannedReps, press.plannedRestSeconds) == (2, 10, 15, 90))
        #expect(press.supersetGroup == 1)
    }

    @Test func bestSetIsTheHighestEstimatedMax() {
        let history = [done(60, [10, 9]), done(70, [5]), done(50, [12])]
        // 70 × 5 → 81.7; 60 × 10 → 80; 50 × 12 → 70.
        #expect(Strength.bestSet(in: history) == LoggedSet(kind: .working, weight: 70, reps: 5, done: true))
        #expect(Strength.bestSet(in: []) == nil)
        // Above 12 reps there is no estimate: the heaviest set counts.
        #expect(Strength.bestSet(in: [done(20, [15]), done(25, [14])])?.weight == 25)
    }

    func plan() -> WatchPlan {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        let start = c.date(from: DateComponents(year: 2026, month: 11, day: 19))!
        let session = WatchPlan.Session(planDayId: "A", kind: .gym, title: "Full body A", minutes: 40)
        let days = (0..<WatchPlan.daysAhead).map { offset in
            let date = c.date(byAdding: .day, value: offset, to: start)!
            return WatchPlan.Day(date: date, weekday: c.component(.weekday, from: date),
                                 sessions: offset == 2 || offset == 5 ? [session] : [])
        }
        return WatchPlan(createdAt: start.addingTimeInterval(3600), days: days)
    }

    @Test func todayAndNextSession() {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        let plan = plan()
        let thursday = c.date(from: DateComponents(year: 2026, month: 11, day: 19, hour: 22))!
        #expect(plan.day(on: thursday, calendar: c)?.sessions.isEmpty == true)
        let next = plan.next(after: thursday, calendar: c)
        #expect(next?.session.title == "Full body A")
        #expect(next?.day.weekday == 7)
        // On the session day, the next one is the one after it.
        let saturday = c.date(from: DateComponents(year: 2026, month: 11, day: 21, hour: 9))!
        #expect(plan.day(on: saturday, calendar: c)?.sessions.count == 1)
        #expect(plan.next(after: saturday, calendar: c)?.day.weekday == 3)
        // Past the last day the watch has no plan for today.
        let later = c.date(from: DateComponents(year: 2026, month: 11, day: 27))!
        #expect(plan.day(on: later, calendar: c) == nil)
        #expect(plan.next(after: later, calendar: c) == nil)
    }

    @Test func roundTripsAndRejectsOtherVersions() throws {
        var plan = plan()
        plan.days[2].sessions[0].exercises = [.init(name: "Squat", entry: done(60, [10]), best: nil)]
        let data = try plan.encoded()
        #expect(WatchPlan.decode(data) == plan)
        plan.version = WatchPlan.currentVersion + 1
        #expect(WatchPlan.decode(try plan.encoded()) == nil)
        #expect(WatchPlan.decode(Data("nope".utf8)) == nil)
    }
}

@Suite("Watch face card — SPEC phase 2W #7")
struct WatchGlanceTests {
    var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    func plan(loggedToday: Bool = false) -> WatchPlan {
        let start = calendar.date(from: DateComponents(year: 2026, month: 11, day: 19))!
        let exercise = WatchPlan.Exercise(name: "Squat", entry: LoggedEntry(exerciseId: "s", plannedSets: 3, plannedRepsMin: 8,
                                                                             plannedReps: 12, plannedRestSeconds: 90), best: nil)
        let days = (0..<3).map { offset in
            let date = calendar.date(byAdding: .day, value: offset, to: start)!
            let sessions = offset == 1 ? [] : [WatchPlan.Session(planDayId: "\(offset)", kind: .gym, title: "Day \(offset)",
                                                                 minutes: 45, exercises: [exercise, exercise],
                                                                 logged: offset == 0 && loggedToday)]
            return WatchPlan.Day(date: date, weekday: calendar.component(.weekday, from: date), sessions: sessions)
        }
        return WatchPlan(createdAt: start, days: days)
    }

    func day(_ d: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: 11, day: d, hour: 12))! }

    @Test func showsTodayRestLoggedOrUnknown() {
        #expect(WatchGlance(plan: plan(), on: day(19), calendar: calendar) == .today(title: "Day 0", exercises: 2, minutes: 45))
        #expect(WatchGlance(plan: plan(loggedToday: true), on: day(19), calendar: calendar) == .logged(title: "Day 0"))
        #expect(WatchGlance(plan: plan(), on: day(20), calendar: calendar) == .rest(nextWeekday: 7, nextTitle: "Day 2"))
        #expect(WatchGlance(plan: plan(), on: day(25), calendar: calendar) == .unknown)
        #expect(WatchGlance(plan: nil, on: day(19), calendar: calendar) == .unknown)
    }

    @Test func redrawsAtEachMidnight() {
        let dates = WatchGlance.refreshDates(plan: plan(), after: day(19), calendar: calendar)
        #expect(dates == [20, 21].map { calendar.date(from: DateComponents(year: 2026, month: 11, day: $0))! })
    }
}

@Suite("Watch plan after a workout on the watch — SPEC phase 2W #5, #7")
struct WatchPlanLoggedTests {
    @Test func marksOnlyThatSessionThatDay() {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        let d0 = c.date(from: DateComponents(year: 2026, month: 11, day: 19))!
        let d1 = c.date(byAdding: .day, value: 1, to: d0)!
        let s = { (id: String) in WatchPlan.Session(planDayId: id, kind: .gym, title: id) }
        var plan = WatchPlan(createdAt: d0, days: [.init(date: d0, weekday: 5, sessions: [s("A"), s("B")]),
                                                   .init(date: d1, weekday: 6, sessions: [s("A")])])
        plan.markLogged(planDayId: "A", on: d0.addingTimeInterval(3600), calendar: c)
        #expect(plan.days[0].sessions.map(\.logged) == [true, false])
        #expect(plan.days[1].sessions.map(\.logged) == [false])
    }
}
