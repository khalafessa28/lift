import Foundation

/// One piece of recovery advice (SPEC §19.4). The UI turns each case into text.
enum RecoveryAdvice: Equatable, Sendable, Hashable {
    /// Trained today: protein still to eat (g; nil when unknown) and the sleep target.
    case postWorkout(proteinLeft: Int?)
    /// Tomorrow trains hard a major group trained hard today: go lighter or swap days.
    case sameMuscleNoRest([MuscleGroup])
    /// Short sleep last night and a hard session today, not yet done: cut sets by a third or go lighter.
    case shortSleepBeforeHard(hours: Double)
    /// Soreness 3 on the last two check-ins that rated it: add a rest day.
    case highSorenessRepeat
}

struct RecoveryInput: Sendable {
    /// Today's plan days still on (drop days already checked in as missed).
    var today: [PlanDraft.Day]
    var tomorrow: [PlanDraft.Day]
    /// A done or partial check-in today, or a Health workout today.
    var trainedToday: Bool
    var sleepLastNight: TimeInterval?
    /// Protein left today in grams; negative when over.
    var proteinLeft: Double?
    /// Recent check-ins (about two weeks), any order.
    var checkIns: [CheckInRecord]
}

/// The recovery rules of SPEC §19.4, in order. Offline, no AI. Sources: SOURCES.md §8.
enum RecoveryAdvisor {
    static let sleepTargetHours = 7...9
    static let shortSleepHours = 6.0
    static let highSoreness = 3

    static func advice(_ input: RecoveryInput, catalog: TrainingCatalog) -> [RecoveryAdvice] {
        var advice: [RecoveryAdvice] = []

        // 1. After a workout.
        if input.trainedToday {
            advice.append(.postWorkout(proteinLeft: input.proteinLeft.map { Int(max(0, $0).rounded()) }))
        }

        // 2. The same major muscle hard today and tomorrow.
        let hardToday = hardGroups(input.today, catalog: catalog)
        let hardTomorrow = hardGroups(input.tomorrow, catalog: catalog)
        let both = MuscleGroup.major.filter { hardToday.contains($0) && hardTomorrow.contains($0) }
        if !both.isEmpty { advice.append(.sameMuscleNoRest(both)) }

        // 3. Short sleep before a hard session (a gym day or a hard class) that is still ahead.
        if !input.trainedToday, let sleep = input.sleepLastNight {
            let hours = sleep / 3600
            let hardSession = input.today.contains { day in
                day.kind == .gym
                    || (day.kind == .class && day.classId.flatMap { catalog.classes[$0] }?.intensity == .hard)
            }
            if hours < shortSleepHours, hardSession {
                advice.append(.shortSleepBeforeHard(hours: (hours * 10).rounded() / 10))
            }
        }

        // 4. High soreness twice in a row.
        let rated = input.checkIns.filter { $0.soreness != nil }.sorted { $0.date < $1.date }.suffix(2)
        if rated.count == 2, rated.allSatisfy({ ($0.soreness ?? 0) >= highSoreness }) {
            advice.append(.highSorenessRepeat)
        }
        return advice
    }

    private static func hardGroups(_ days: [PlanDraft.Day], catalog: TrainingCatalog) -> Set<MuscleGroup> {
        days.reduce(into: []) { $0.formUnion(WeeklyVolume.hardGroups(of: $1, catalog: catalog)) }
    }
}

/// Sessions done against planned, one calendar week at a time (SPEC §19.4).
struct WeekAttendance: Equatable, Sendable {
    enum Verdict: Equatable, Sendable {
        /// Nothing was planned yet (before the plan started, or early in the week).
        case noPlan
        /// At most one session short: one missed day never decides a week.
        case onTrack
        case slipping
    }

    var weekStart: Date
    var isCurrent: Bool
    /// Sessions planned on days that have passed (today once it has a check-in).
    var planned: Int
    var done: Int
    var partial: Int

    /// Done counts 1, partial ½, capped at what was planned.
    var score: Double { min(Double(planned), Double(done) + Double(partial) / 2) }
    /// 0…1; 0 when nothing was planned.
    var share: Double { planned > 0 ? score / Double(planned) : 0 }

    var verdict: Verdict {
        guard planned > 0 else { return .noPlan }
        return Double(planned) - score <= 1 ? .onTrack : .slipping
    }
}

enum TrainingAttendance {
    /// The last `count` calendar weeks, oldest first, the current week last.
    /// - Parameters:
    ///   - sessionsByWeekday: planned sessions per `Calendar` weekday (rest days left out).
    ///   - since: when the plan started; earlier days plan nothing.
    static func weeks(sessionsByWeekday: [Int: Int], checkIns: [CheckInRecord], since: Date, now: Date,
                      count: Int = 5, calendar: Calendar) -> [WeekAttendance] {
        let today = calendar.startOfDay(for: now)
        let firstDay = calendar.startOfDay(for: since)
        let checkedInToday = checkIns.contains { calendar.isDate($0.date, inSameDayAs: now) && $0.status != .missed }

        return (0..<max(count, 0)).reversed().compactMap { back -> WeekAttendance? in
            guard let anchor = calendar.date(byAdding: .day, value: -7 * back, to: today),
                  let week = calendar.dateInterval(of: .weekOfYear, for: anchor) else { return nil }
            var planned = 0
            var day = week.start
            while day < week.end {
                let counts = day < today || (day == today && checkedInToday)
                if counts, day >= firstDay {
                    planned += sessionsByWeekday[calendar.component(.weekday, from: day)] ?? 0
                }
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
            }
            let inWeek = checkIns.filter { week.contains($0.date) && $0.date < week.end }
            return WeekAttendance(weekStart: week.start, isCurrent: back == 0, planned: planned,
                                  done: inWeek.filter { $0.status == .done }.count,
                                  partial: inWeek.filter { $0.status == .partial }.count)
        }
    }
}
