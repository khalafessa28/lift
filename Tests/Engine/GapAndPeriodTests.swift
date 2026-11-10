import Foundation
import Testing
@testable import Lift

@Suite("GapAnalyzer — SPEC §11.1")
struct GapAnalyzerTests {
    let target = Macros(kcal: 2500, protein: 170, carbs: 300, fat: 70)

    @Test func remainingIsTargetMinusEaten() {
        let s = GapAnalyzer.status(eaten: Macros(kcal: 1000, protein: 60, carbs: 100, fat: 40), target: target)
        #expect(s.remaining == Macros(kcal: 1500, protein: 110, carbs: 200, fat: 30))
    }

    /// Every value has the same band: short below 90 % of its target, over above 110 %.
    @Test func shortAndOverAreTheSameForAllFour() {
        let short = GapAnalyzer.status(eaten: Macros(kcal: 2249, protein: 152, carbs: 269, fat: 62), target: target)
        #expect(short.flags == Set(Nutrient.allCases.map(DayFlag.short)))
        let over = GapAnalyzer.status(eaten: Macros(kcal: 2751, protein: 188, carbs: 331, fat: 78), target: target)
        #expect(over.flags == Set(Nutrient.allCases.map(DayFlag.over)))
        let edge = GapAnalyzer.status(eaten: Macros(kcal: 2250, protein: 187, carbs: 270, fat: 77), target: target)
        #expect(edge.flags.isEmpty)                       // exactly −10 % / +10 % is still in
    }

    @Test func zeroTargetsRaiseNoFlags() {
        let s = GapAnalyzer.status(eaten: Macros(kcal: 500, protein: 10, carbs: 10, fat: 10), target: .zero)
        #expect(s.flags.isEmpty)
    }

    @Test func flagsListInAFixedOrder() {
        #expect(DayFlag.allCases.first == .short(.calories))
        #expect(DayFlag.allCases.count == 8)
    }
}

@Suite("PeriodAnalyzer — SPEC §11.2")
struct PeriodAnalyzerTests {
    let target = Macros(kcal: 2500, protein: 170, carbs: 300, fat: 70)
    let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    /// 2026-11-02 is a Monday.
    func day(_ offset: Int) -> Date {
        calendar.date(byAdding: .day, value: offset, to: calendar.date(from: DateComponents(year: 2026, month: 11, day: 2))!)!
    }

    @Test func notEnoughDataUnderThreeDays() {
        let days = [DayRecord(date: day(0), eaten: target), DayRecord(date: day(1), eaten: target)]
        let s = PeriodAnalyzer.summarize(days: days, target: target, calendar: calendar)
        #expect(s.insights == [.notEnoughData])
    }

    @Test func onTrackWhenNothingStandsOut() {
        let days = (0..<7).map { DayRecord(date: day($0), eaten: target) }
        let s = PeriodAnalyzer.summarize(days: days, target: target, calendar: calendar)
        #expect(s.insights == [.onTrack(days: 7)])
        #expect(s.average == target)
    }

    @Test func everyValueCanBeShortOrOverOften() {
        // 10 days: protein 125 g (45 short) on 8 days, fat 90 g (20 over) on 5 days, carbs 240 g (60 short) on 4.
        let days = (0..<10).map { i in
            DayRecord(date: day(i), eaten: Macros(kcal: 2500, protein: i < 8 ? 125 : 170,
                                                  carbs: i < 4 ? 240 : 300, fat: i < 5 ? 90 : 70))
        }
        let s = PeriodAnalyzer.summarize(days: days, target: target, calendar: calendar)
        #expect(s.shortDays[.protein] == 8)
        #expect(s.overDays[.fat] == 5)
        #expect(s.shortDays[.carbs] == 4)
        // Ranked by how often, not by which value it is.
        #expect(s.insights == [.shortOften(.protein, days: 8, of: 10, average: 45),
                               .overOften(.fat, days: 5, of: 10, average: 20),
                               .shortOften(.carbs, days: 4, of: 10, average: 60)])
    }

    @Test func carbsOrCaloriesShortCountToo() {
        let days = (0..<6).map { DayRecord(date: day($0), eaten: Macros(kcal: 2000, protein: 170, carbs: 200, fat: 70)) }
        let s = PeriodAnalyzer.summarize(days: days, target: target, calendar: calendar)
        #expect(s.insights == [.shortOften(.calories, days: 6, of: 6, average: 500),
                               .shortOften(.carbs, days: 6, of: 6, average: 100)])
    }

    @Test func rareEventsAreNotInsights() {
        // 1 short day out of 10 is not "often".
        let days = (0..<10).map { i in
            DayRecord(date: day(i), eaten: Macros(kcal: 2500, protein: i == 0 ? 100 : 170, carbs: 300, fat: 70))
        }
        let s = PeriodAnalyzer.summarize(days: days, target: target, calendar: calendar)
        #expect(s.insights == [.onTrack(days: 10)])
    }

    @Test func detectsHighFatWeekdays() {
        // Three weeks; Fridays (offset 4) and Saturdays (offset 5) at 110 g fat, others 60 g.
        let days = (0..<21).map { i -> DayRecord in
            let weekend = i % 7 == 4 || i % 7 == 5
            return DayRecord(date: day(i), eaten: Macros(kcal: 2400, protein: 170, carbs: 280, fat: weekend ? 110 : 60))
        }
        let s = PeriodAnalyzer.summarize(days: days, target: target, calendar: calendar)
        #expect(s.higherWeekdays[.fat] == [6, 7])     // Calendar weekday: Friday 6, Saturday 7
        #expect(s.insights.contains(.higherOn(.fat, weekdays: [6, 7])))
    }

    @Test func calorieOverOften() {
        let days = (0..<6).map { DayRecord(date: day($0), eaten: Macros(kcal: 2900, protein: 170, carbs: 380, fat: 70)) }
        let s = PeriodAnalyzer.summarize(days: days, target: target, calendar: calendar)
        #expect(s.insights.contains(.overOften(.calories, days: 6, of: 6, average: 400)))
        #expect(s.insights.contains(.overOften(.carbs, days: 6, of: 6, average: 80)))
    }
}
