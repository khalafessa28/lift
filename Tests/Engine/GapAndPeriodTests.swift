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

    @Test func proteinShortBelowNinetyPercent() {
        let short = GapAnalyzer.status(eaten: Macros(kcal: 2400, protein: 152, carbs: 300, fat: 60), target: target)
        #expect(short.flags.contains(.proteinShort))      // 152 < 153
        let ok = GapAnalyzer.status(eaten: Macros(kcal: 2400, protein: 153, carbs: 300, fat: 60), target: target)
        #expect(!ok.flags.contains(.proteinShort))
    }

    @Test func fatAndCarbsOverAboveHundredTenPercent() {
        let s = GapAnalyzer.status(eaten: Macros(kcal: 2500, protein: 170, carbs: 331, fat: 78), target: target)
        #expect(s.flags.contains(.fatOver))               // 78 > 77
        #expect(s.flags.contains(.carbsOver))             // 331 > 330
        let edge = GapAnalyzer.status(eaten: Macros(kcal: 2500, protein: 170, carbs: 330, fat: 77), target: target)
        #expect(!edge.flags.contains(.fatOver))
        #expect(!edge.flags.contains(.carbsOver))
    }

    @Test func calorieOverNeedsMoreThanHundredKcal() {
        let edge = GapAnalyzer.status(eaten: Macros(kcal: 2600, protein: 170, carbs: 300, fat: 70), target: target)
        #expect(!edge.flags.contains(.calorieOver))
        let over = GapAnalyzer.status(eaten: Macros(kcal: 2601, protein: 170, carbs: 300, fat: 70), target: target)
        #expect(over.flags.contains(.calorieOver))
    }

    @Test func zeroTargetsRaiseNoFlags() {
        let s = GapAnalyzer.status(eaten: Macros(kcal: 500, protein: 10, carbs: 10, fat: 10), target: .zero)
        #expect(s.flags.subtracting([.calorieOver]).isEmpty)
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

    @Test func proteinShortAndFatOverAreRankedFirst() {
        // 10 days: protein 125 g (45 short) on 8 days, fat 90 g on 5 days.
        let days = (0..<10).map { i in
            DayRecord(date: day(i), eaten: Macros(kcal: 2500, protein: i < 8 ? 125 : 170, carbs: 300, fat: i < 5 ? 90 : 70))
        }
        let s = PeriodAnalyzer.summarize(days: days, target: target, calendar: calendar)
        #expect(s.proteinShortDays == 8)
        #expect(s.fatOverDays == 5)
        #expect(s.insights.first == .proteinShortOften(days: 8, of: 10, averageGapGrams: 45))
        #expect(s.insights.dropFirst().first == .fatOverOften(days: 5, of: 10, averageExcessGrams: 20))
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
        #expect(s.highFatWeekdays == [6, 7])     // Calendar weekday: Friday 6, Saturday 7
        #expect(s.insights.contains(.fatHigherOn(weekdays: [6, 7])))
    }

    @Test func calorieOverOften() {
        let days = (0..<6).map { DayRecord(date: day($0), eaten: Macros(kcal: 2900, protein: 170, carbs: 380, fat: 70)) }
        let s = PeriodAnalyzer.summarize(days: days, target: target, calendar: calendar)
        #expect(s.insights.contains(.calorieOverOften(days: 6, of: 6, averageExcessKcal: 400)))
    }
}
