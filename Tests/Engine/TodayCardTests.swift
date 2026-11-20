import Foundation
import Testing
@testable import Lift

@Suite("Today's workout widget — SPEC phase 3 #3")
struct TodayCardTests {
    var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    func exercise(_ name: String) -> WatchPlan.Exercise {
        WatchPlan.Exercise(name: name, entry: LoggedEntry(exerciseId: name, plannedSets: 3, plannedRepsMin: 8,
                                                          plannedReps: 12, plannedRestSeconds: 90), best: nil)
    }

    /// 19 Nov: gym "Legs" (squat, leg press); 20 Nov: rest; 21 Nov: gym "Push" (bench); 22 Nov: cardio.
    func plan(loggedToday: Bool = false) -> WatchPlan {
        let start = calendar.date(from: DateComponents(year: 2026, month: 11, day: 19))!
        let sessions: [[WatchPlan.Session]] = [
            [.init(planDayId: "L", kind: .gym, title: "Legs", minutes: 50,
                   exercises: [exercise("Squat"), exercise("Leg press")], logged: loggedToday)],
            [],
            [.init(planDayId: "P", kind: .gym, title: "Push", minutes: 40, exercises: [exercise("Bench press")])],
            [.init(planDayId: "C", kind: .cardio, title: "Run", minutes: 30)],
        ]
        let days = sessions.enumerated().map { offset, s in
            let date = calendar.date(byAdding: .day, value: offset, to: start)!
            return WatchPlan.Day(date: date, weekday: calendar.component(.weekday, from: date), sessions: s)
        }
        return WatchPlan(createdAt: start, days: days)
    }

    func day(_ d: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: 11, day: d, hour: 9))! }

    @Test func todayListsItsExercises() {
        let card = TodayCard(plan: plan(), on: day(19), calendar: calendar)
        #expect(card.glance == .today(title: "Legs", exercises: 2, minutes: 50))
        #expect(card.kind == .gym)
        #expect(card.exercises == ["Squat", "Leg press"])
        #expect(card.nextTitle == nil)
    }

    @Test func loggedLooksAheadToTheNextSession() {
        let card = TodayCard(plan: plan(loggedToday: true), on: day(19), calendar: calendar)
        #expect(card.glance == .logged(title: "Legs"))
        #expect(card.exercises.isEmpty)
        #expect(card.nextTitle == "Push")
        #expect(card.nextWeekday == 7) // Saturday 21 Nov
    }

    @Test func restDayShowsTheNextSessionsExercises() {
        let card = TodayCard(plan: plan(), on: day(20), calendar: calendar)
        #expect(card.glance == .rest(nextWeekday: 7, nextTitle: "Push"))
        #expect(card.kind == .gym)
        #expect(card.exercises == ["Bench press"])
    }

    @Test func cardioHasNoExerciseList() {
        let card = TodayCard(plan: plan(), on: day(22), calendar: calendar)
        #expect(card.glance == .today(title: "Run", exercises: 0, minutes: 30))
        #expect(card.kind == .cardio)
        #expect(card.exercises.isEmpty)
    }

    @Test func noPlanOrBeyondItIsUnknown() {
        #expect(TodayCard(plan: nil, on: day(19), calendar: calendar).glance == .unknown)
        let beyond = TodayCard(plan: plan(), on: day(28), calendar: calendar)
        #expect(beyond.glance == .unknown && beyond.exercises.isEmpty && beyond.kind == nil)
    }
}
