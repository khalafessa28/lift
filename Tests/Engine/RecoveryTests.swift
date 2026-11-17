import Foundation
import Testing
@testable import Lift

@Suite("Recovery and attendance — SPEC §19.4")
struct RecoveryTests {
    let catalog = try! ExerciseLibrary.loadBundled().catalog

    var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Riyadh")!
        c.firstWeekday = 1
        return c
    }()

    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    func gym(_ weekday: Int, _ ids: [String], sets: Int = 4) -> PlanDraft.Day {
        .init(weekday: weekday, kind: .gym,
              items: ids.map { .init(exerciseId: $0, sets: sets, repsMin: 8, reps: 12, restSeconds: 90) })
    }

    func checkIn(_ d: Date, _ status: CheckInStatus = .done, soreness: Int? = nil) -> CheckInRecord {
        CheckInRecord(date: d, planDayId: nil, kind: .gym, title: "", status: status, soreness: soreness)
    }

    func input(today: [PlanDraft.Day] = [], tomorrow: [PlanDraft.Day] = [], trained: Bool = false,
               sleepHours: Double? = nil, proteinLeft: Double? = nil,
               checkIns: [CheckInRecord] = []) -> RecoveryInput {
        RecoveryInput(today: today, tomorrow: tomorrow, trainedToday: trained,
                      sleepLastNight: sleepHours.map { $0 * 3600 }, proteinLeft: proteinLeft, checkIns: checkIns)
    }

    // MARK: Advisor

    @Test func postWorkoutOnlyAfterTraining() {
        #expect(RecoveryAdvisor.advice(input(trained: true, proteinLeft: 39.6), catalog: catalog)
                == [.postWorkout(proteinLeft: 40)])
        #expect(RecoveryAdvisor.advice(input(trained: true, proteinLeft: -12), catalog: catalog)
                == [.postWorkout(proteinLeft: 0)])
        #expect(RecoveryAdvisor.advice(input(trained: true), catalog: catalog) == [.postWorkout(proteinLeft: nil)])
        #expect(RecoveryAdvisor.advice(input(proteinLeft: 50), catalog: catalog).isEmpty)
    }

    @Test func sameMajorMuscleHardTomorrow() {
        let legs = gym(3, ["Barbell_Squat"])
        let legsAgain = gym(4, ["Leg_Press"])
        let upper = gym(4, ["Dumbbell_Bench_Press"])
        #expect(RecoveryAdvisor.advice(input(today: [legs], tomorrow: [legsAgain]), catalog: catalog)
                == [.sameMuscleNoRest([.quads])])
        #expect(RecoveryAdvisor.advice(input(today: [legs], tomorrow: [upper]), catalog: catalog).isEmpty)
        // Under 4 sets is not hard.
        #expect(RecoveryAdvisor.advice(input(today: [gym(3, ["Barbell_Squat"], sets: 3)], tomorrow: [legsAgain]),
                                       catalog: catalog).isEmpty)
        // A hard class tomorrow counts too.
        let spin = PlanDraft.Day(weekday: 4, kind: .class, classId: "spinning")
        #expect(RecoveryAdvisor.advice(input(today: [legs], tomorrow: [spin]), catalog: catalog)
                == [.sameMuscleNoRest([.quads])])
    }

    @Test func shortSleepBeforeHardSession() {
        let legs = gym(3, ["Barbell_Squat"], sets: 2)
        #expect(RecoveryAdvisor.advice(input(today: [legs], sleepHours: 5.24), catalog: catalog)
                == [.shortSleepBeforeHard(hours: 5.2)])
        #expect(RecoveryAdvisor.advice(input(today: [legs], sleepHours: 6.5), catalog: catalog).isEmpty)
        // Unknown sleep, a rest day, a light class or a session already done: nothing.
        #expect(RecoveryAdvisor.advice(input(today: [legs]), catalog: catalog).isEmpty)
        #expect(RecoveryAdvisor.advice(input(sleepHours: 4), catalog: catalog).isEmpty)
        let yoga = PlanDraft.Day(weekday: 3, kind: .class, classId: "yoga")
        #expect(RecoveryAdvisor.advice(input(today: [yoga], sleepHours: 4), catalog: catalog).isEmpty)
        let spin = PlanDraft.Day(weekday: 3, kind: .class, classId: "spinning")
        #expect(RecoveryAdvisor.advice(input(today: [spin], sleepHours: 4), catalog: catalog)
                == [.shortSleepBeforeHard(hours: 4)])
        #expect(!RecoveryAdvisor.advice(input(today: [legs], trained: true, sleepHours: 4), catalog: catalog)
                    .contains(.shortSleepBeforeHard(hours: 4)))
    }

    @Test func highSorenessTwiceInARow() {
        let a = date(2026, 11, 14), b = date(2026, 11, 15), c = date(2026, 11, 16)
        #expect(RecoveryAdvisor.advice(input(checkIns: [checkIn(b, soreness: 3), checkIn(a, soreness: 3)]),
                                       catalog: catalog) == [.highSorenessRepeat])
        #expect(RecoveryAdvisor.advice(input(checkIns: [checkIn(a, soreness: 3), checkIn(b, soreness: 2)]),
                                       catalog: catalog).isEmpty)
        // A check-in without soreness does not break the pair.
        #expect(RecoveryAdvisor.advice(input(checkIns: [checkIn(a, soreness: 3), checkIn(b), checkIn(c, soreness: 3)]),
                                       catalog: catalog) == [.highSorenessRepeat])
        #expect(RecoveryAdvisor.advice(input(checkIns: [checkIn(a, soreness: 3)]), catalog: catalog).isEmpty)
    }

    @Test func adviceComesInSpecOrder() {
        let legs = gym(3, ["Barbell_Squat"])
        let all = RecoveryAdvisor.advice(
            input(today: [legs], tomorrow: [gym(4, ["Leg_Press"])], trained: true, sleepHours: 5, proteinLeft: 30,
                  checkIns: [checkIn(date(2026, 11, 15), soreness: 3), checkIn(date(2026, 11, 16), soreness: 3)]),
            catalog: catalog)
        #expect(all == [.postWorkout(proteinLeft: 30), .sameMuscleNoRest([.quads]), .highSorenessRepeat])
    }

    // MARK: Attendance

    /// Plan: Sunday, Tuesday, Thursday. Today: Thursday 19 Nov 2026, not yet checked in.
    @Test func weeklyAttendance() {
        let sessions = [1: 1, 3: 1, 5: 1]
        let checkIns = [
            // This week: Sunday done, Tuesday missed.
            checkIn(date(2026, 11, 15)), checkIn(date(2026, 11, 17), .missed),
            // Last week: Sunday done, Tuesday partial, Thursday nothing.
            checkIn(date(2026, 11, 8)), checkIn(date(2026, 11, 10), .partial),
            // Two weeks ago: all three done.
            checkIn(date(2026, 11, 1)), checkIn(date(2026, 11, 3)), checkIn(date(2026, 11, 5)),
        ]
        let weeks = TrainingAttendance.weeks(sessionsByWeekday: sessions, checkIns: checkIns,
                                             since: date(2026, 10, 28), now: date(2026, 11, 19, 9),
                                             count: 5, calendar: calendar)
        #expect(weeks.count == 5)
        let current = weeks[4]
        #expect(current.isCurrent)
        #expect(current.planned == 2 && current.done == 1 && current.partial == 0)
        #expect(current.verdict == .onTrack)   // one missed day never decides a week

        #expect(weeks[3].planned == 3 && weeks[3].done == 1 && weeks[3].partial == 1)
        #expect(weeks[3].verdict == .slipping)  // 1.5 of 3

        #expect(weeks[2].planned == 3 && weeks[2].done == 3)
        #expect(weeks[2].verdict == .onTrack)

        // The plan started on Wednesday 28 Oct: only Thursday 29 Oct counts that week; before it, nothing.
        #expect(weeks[1].planned == 1 && weeks[1].done == 0)
        #expect(weeks[1].verdict == .onTrack)
        #expect(weeks[0].planned == 0 && weeks[0].verdict == .noPlan)
    }

    @Test func todayCountsOnceCheckedIn() {
        let sessions = [5: 1]
        let now = date(2026, 11, 19, 20)
        let before = TrainingAttendance.weeks(sessionsByWeekday: sessions, checkIns: [], since: .distantPast,
                                              now: now, count: 1, calendar: calendar)
        #expect(before[0].planned == 0 && before[0].verdict == .noPlan)
        let after = TrainingAttendance.weeks(sessionsByWeekday: sessions, checkIns: [checkIn(date(2026, 11, 19, 18))],
                                             since: .distantPast, now: now, count: 1, calendar: calendar)
        #expect(after[0].planned == 1 && after[0].done == 1 && after[0].verdict == .onTrack)
    }

    @Test func extraSessionsDoNotPushPastPlanned() {
        let w = TrainingAttendance.weeks(sessionsByWeekday: [1: 1], checkIns: [checkIn(date(2026, 11, 15)),
                                                                               checkIn(date(2026, 11, 16))],
                                         since: .distantPast, now: date(2026, 11, 19), count: 1, calendar: calendar)
        #expect(w[0].planned == 1 && w[0].done == 2 && w[0].share == 1)
    }
}
