import Foundation

/// What the watch needs to train without the phone (SPEC phase 2W #1): the coming days of the plan, each
/// gym session with the sets the phone would start it with, and the best past set per exercise. The phone
/// sends it over WatchConnectivity (device to device) whenever the plan or the log changes.
struct WatchPlan: Codable, Equatable, Sendable {
    /// The application-context key the plan travels under.
    static let contextKey = "plan"
    /// Bumped when the format changes; the watch ignores a plan it can't read.
    static let currentVersion = 1
    /// Days covered from the day it was made, so a watch away from the phone still knows the week.
    static let daysAhead = 7

    var version: Int = currentVersion
    var createdAt: Date
    /// How weights are shown; they are always sent in kg.
    var unit: WeightUnit = .kg
    /// Consecutive days from `createdAt`'s day, rest days included.
    var days: [Day]
    /// The owner's bar and plates for the plate calculator (SPEC §7, phase 2W #6).
    var barKg: Double = 20
    var plates: [PlateStock] = PlateCalculator.standardPlates

    struct Day: Codable, Hashable, Sendable {
        /// Start of the day in the phone's calendar.
        var date: Date
        /// Calendar weekday, 1 = Sunday … 7 = Saturday.
        var weekday: Int
        /// Training sessions that day; empty on a rest day.
        var sessions: [Session] = []
    }

    struct Session: Codable, Hashable, Sendable {
        var planDayId: String
        var kind: PlanDayKind
        /// Already in the phone's language.
        var title: String
        /// Estimated minutes for a gym day, the planned minutes for cardio.
        var minutes: Int?
        var exercises: [Exercise] = []
        /// A workout for this session was already finished that day.
        var logged: Bool = false
    }

    struct Exercise: Codable, Hashable, Sendable {
        /// Already in the phone's language.
        var name: String
        /// What the workout starts with: planned sets, reps and rest, warm-ups and working sets.
        var entry: LoggedEntry
        /// The best set ever done for this exercise (highest estimated 1RM), if any.
        var best: LoggedSet?
        /// Past sets that decide records (SPEC phase 2W #6): per weight, the most reps and the most reps
        /// within the 1RM estimate's range. Nil from older phones.
        var history: [LoggedSet]? = nil
    }

    /// The day matching `date`, nil when the plan doesn't reach it.
    func day(on date: Date, calendar: Calendar = .current) -> Day? {
        days.first { calendar.isDate($0.date, inSameDayAs: date) }
    }

    /// Marks a session done on the watch as logged, until the phone's next plan says so too.
    mutating func markLogged(planDayId: String?, on date: Date, calendar: Calendar = .current) {
        guard let planDayId, let d = days.firstIndex(where: { calendar.isDate($0.date, inSameDayAs: date) }) else { return }
        for s in days[d].sessions.indices where days[d].sessions[s].planDayId == planDayId {
            days[d].sessions[s].logged = true
        }
    }

    /// The first session on a day after `date`.
    func next(after date: Date, calendar: Calendar = .current) -> (day: Day, session: Session)? {
        let start = calendar.startOfDay(for: date)
        for day in days where day.date > start {
            if let session = day.sessions.first { return (day, session) }
        }
        return nil
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(self)
    }

    /// Nil for data from another format version or that doesn't decode.
    static func decode(_ data: Data) -> WatchPlan? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let plan = try? decoder.decode(WatchPlan.self, from: data), plan.version == currentVersion else { return nil }
        return plan
    }
}

extension Strength {
    /// The fewest past sets that give the same records as all of them (`records(of:against:)`): for each
    /// weight, the set with the most reps and the one with the most reps the 1RM estimate still covers.
    static func recordSets(in history: [LoggedEntry]) -> [LoggedSet] {
        let sets = history.flatMap(countingSets)
        var byWeight: [Double: [LoggedSet]] = [:]
        for set in sets { byWeight[set.weight ?? 0, default: []].append(set) }
        return byWeight.keys.sorted().flatMap { weight -> [LoggedSet] in
            let group = byWeight[weight] ?? []
            let most = group.max { ($0.reps ?? 0) < ($1.reps ?? 0) }
            let estimable = group.filter { ($0.reps ?? 0) <= maxRepsForEstimate }.max { ($0.reps ?? 0) < ($1.reps ?? 0) }
            let picked = [most, estimable].compactMap { $0 }.map { LoggedSet(kind: .working, weight: $0.weight, reps: $0.reps, done: true) }
            return picked.count == 2 && picked[0] == picked[1] ? [picked[0]] : picked
        }
    }

    /// The set with the highest estimated 1RM across `history`; heavier wins a tie. Sets above the
    /// estimate's rep limit count by weight when nothing else has an estimate.
    static func bestSet(in history: [LoggedEntry]) -> LoggedSet? {
        let sets = history.flatMap(countingSets)
        let estimated = sets.compactMap { set in estimatedMax(weight: set.weight, reps: set.reps).map { (set, $0) } }
        if let best = estimated.max(by: { ($0.1, $0.0.weight ?? 0) < ($1.1, $1.0.weight ?? 0) }) { return best.0 }
        return sets.max { ($0.weight ?? 0, $0.reps ?? 0) < ($1.weight ?? 0, $1.reps ?? 0) }
    }
}
