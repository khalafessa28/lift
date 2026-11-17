import Foundation

/// Why a starter plan looks the way it does; the UI turns it into the "why this split" line.
enum PlanRationale: Equatable, Sendable {
    case fullBody(days: Int)
    /// Four days, upper and lower twice.
    case upperLower
    /// Upper / lower on 2 or 6 days.
    case upperLowerDays(Int)
    /// Upper and lower days plus one full-body day (3 or 5 days).
    case upperLowerFull(days: Int)
    case pushPullLegs(days: Int)
    case classesOnly(days: Int)
    case mixed(gymDays: Int, classDays: Int)
    case homeFullBody(days: Int)
    case homeUpperLower(days: Int)
}

/// Names of starter plan days; the UI localizes them.
enum PlanDayLabel: String, Equatable, Sendable {
    case fullBodyA, fullBodyB, fullBodyC, upperA, upperB, lowerA, lowerB, push, pull, legs
    case homeFullA, homeFullB, homeFullC, homeUpper, homeLower
}

struct StarterPlan: Equatable, Sendable {
    var draft: PlanDraft
    var rationale: PlanRationale
    /// One label per day of `draft.days` (nil for class and rest days).
    var labels: [PlanDayLabel?]
}

/// Offline templates chosen by days and modality (SPEC §19.2).
enum StarterPlans {
    struct Profile: Equatable, Sendable {
        var daysPerWeek: Int
        var preferredWeekdays: [Int] = []
        var modality: TrainingModality
        var experience: TrainingExperience
        var sessionMinutes: Int = 60
        var goal: TrainingGoal = .recomposition
    }

    private struct Slot {
        var id: String
        var compound: Bool
    }

    private static func c(_ id: String) -> Slot { Slot(id: id, compound: true) }
    private static func i(_ id: String) -> Slot { Slot(id: id, compound: false) }

    // Compound lifts first, then isolation work. The last slots are dropped first when a session runs long.
    private static let templates: [PlanDayLabel: [Slot]] = [
        .fullBodyA: [c("Barbell_Squat"), c("Dumbbell_Bench_Press"), c("Wide-Grip_Lat_Pulldown"),
                     c("Romanian_Deadlift"), c("Dumbbell_Shoulder_Press"), i("Plank")],
        .fullBodyB: [c("Leg_Press"), c("Incline_Dumbbell_Press"), c("Seated_Cable_Rows"),
                     c("Barbell_Hip_Thrust"), i("Side_Lateral_Raise"), i("Cable_Crunch")],
        .fullBodyC: [c("Dumbbell_Lunges"), c("Machine_Bench_Press"), c("One-Arm_Dumbbell_Row"),
                     i("Seated_Leg_Curl"), i("Face_Pull"), i("Dumbbell_Bicep_Curl"),
                     i("Triceps_Pushdown_-_Rope_Attachment")],
        .upperA: [c("Barbell_Bench_Press_-_Medium_Grip"), c("Seated_Cable_Rows"), c("Dumbbell_Shoulder_Press"),
                  c("Wide-Grip_Lat_Pulldown"), i("Side_Lateral_Raise"), i("Dumbbell_Bicep_Curl"),
                  i("Triceps_Pushdown_-_Rope_Attachment")],
        .lowerA: [c("Barbell_Squat"), c("Romanian_Deadlift"), c("Leg_Press"), i("Lying_Leg_Curls"),
                  i("Standing_Calf_Raises"), i("Plank")],
        .upperB: [c("Incline_Dumbbell_Press"), c("One-Arm_Dumbbell_Row"), c("Machine_Shoulder_Military_Press"),
                  c("Close-Grip_Front_Lat_Pulldown"), i("Butterfly"), i("Face_Pull"), i("Hammer_Curls"),
                  i("Cable_Rope_Overhead_Triceps_Extension")],
        .lowerB: [c("Barbell_Hip_Thrust"), c("Hack_Squat"), c("Dumbbell_Lunges"), i("Seated_Leg_Curl"),
                  i("Leg_Extensions"), i("Standing_Calf_Raises"), i("Hanging_Leg_Raise")],
        .push: [c("Barbell_Bench_Press_-_Medium_Grip"), c("Incline_Dumbbell_Press"), c("Dumbbell_Shoulder_Press"),
                i("Side_Lateral_Raise"), i("Butterfly"), i("Triceps_Pushdown_-_Rope_Attachment"),
                i("Cable_Rope_Overhead_Triceps_Extension")],
        .pull: [c("Wide-Grip_Lat_Pulldown"), c("Bent_Over_Barbell_Row"), c("Seated_Cable_Rows"), i("Face_Pull"),
                i("Dumbbell_Bicep_Curl"), i("Hammer_Curls")],
        .legs: [c("Barbell_Squat"), c("Romanian_Deadlift"), c("Leg_Press"), i("Lying_Leg_Curls"),
                c("Barbell_Hip_Thrust"), i("Standing_Calf_Raises"), i("Cable_Crunch")],
        // Home: a pair of dumbbells and the floor; no bench, bar or machines.
        .homeFullA: [c("Dumbbell_Squat"), c("Pushups"), c("Bent_Over_Two-Dumbbell_Row"),
                     c("Stiff-Legged_Dumbbell_Deadlift"), c("Dumbbell_Shoulder_Press"), i("Plank")],
        .homeFullB: [c("Split_Squat_with_Dumbbells"), c("Pushups"), c("One-Arm_Dumbbell_Row"),
                     i("Single_Leg_Glute_Bridge"), i("Side_Lateral_Raise"), i("Dead_Bug")],
        .homeFullC: [c("Dumbbell_Lunges"), c("Pushups"), c("Bent_Over_Two-Dumbbell_Row"),
                     c("Stiff-Legged_Dumbbell_Deadlift"), i("Dumbbell_Bicep_Curl"),
                     i("Standing_Dumbbell_Triceps_Extension")],
        .homeUpper: [c("Pushups"), c("Bent_Over_Two-Dumbbell_Row"), c("Dumbbell_Shoulder_Press"),
                     c("One-Arm_Dumbbell_Row"), i("Side_Lateral_Raise"), i("Dumbbell_Bicep_Curl"),
                     i("Standing_Dumbbell_Triceps_Extension")],
        .homeLower: [c("Dumbbell_Squat"), c("Stiff-Legged_Dumbbell_Deadlift"), c("Split_Squat_with_Dumbbells"),
                     i("Single_Leg_Glute_Bridge"), i("Plank"), i("Dead_Bug")],
    ]

    /// Exercises a home plan may use: no bench, bar, cable or machine.
    static let homeExerciseIds: Set<String> = Set(
        [PlanDayLabel.homeFullA, .homeFullB, .homeFullC, .homeUpper, .homeLower].flatMap { label in
            (templates[label] ?? []).map(\.id)
        })

    /// Exercise ids every template uses — the library must contain them.
    static var exerciseIds: Set<String> { Set(templates.values.flatMap { $0.map(\.id) }) }

    /// Classes rotated for class days, never two hard ones in a row.
    static let classRotation = ["spinning", "pilates", "bodypump", "yoga", "hiit", "boxing", "circuit"]
    static let mixedClassRotation = ["spinning", "yoga", "boxing"]

    /// Default training weekdays (1 = Sunday … 7 = Saturday), spread out and keeping Friday free when possible.
    static func defaultWeekdays(_ days: Int) -> [Int] {
        switch days {
        case ...1: [1]
        case 2: [1, 4]
        case 3: [1, 3, 5]
        case 4: [1, 2, 4, 5]
        case 5: [1, 2, 3, 5, 7]
        case 6: [1, 2, 3, 4, 5, 7]
        default: [1, 2, 3, 4, 5, 6, 7]
        }
    }

    static func weekdays(for profile: Profile) -> [Int] {
        let days = min(max(profile.daysPerWeek, 1), 7)
        let preferred = Array(Set(profile.preferredWeekdays.filter { (1...7).contains($0) })).sorted()
        if preferred.count >= days {
            return spread(preferred, count: days)
        }
        // Fill from the default spread with days the owner didn't name.
        var chosen = preferred
        for day in defaultWeekdays(days) + defaultWeekdays(7) where chosen.count < days {
            if !chosen.contains(day) { chosen.append(day) }
        }
        return chosen.sorted()
    }

    /// Picks `count` days out of `days`, as evenly spaced as possible.
    private static func spread(_ days: [Int], count: Int) -> [Int] {
        guard count < days.count else { return days }
        guard count > 1 else { return [days[0]] }
        let step = Double(days.count - 1) / Double(count - 1)
        return (0..<count).map { days[Int((Double($0) * step).rounded())] }
    }

    /// The first (recommended) plan for the profile.
    static func plan(for profile: Profile, catalog: TrainingCatalog) -> StarterPlan {
        options(for: profile, catalog: catalog)[0]
    }

    /// Plans that suit the profile, recommended first (SPEC §19.2). Alternatives are kept only when the
    /// plan checker finds nothing; the first is always kept.
    static func options(for profile: Profile, catalog: TrainingCatalog) -> [StarterPlan] {
        let weekdays = weekdays(for: profile)
        let days = weekdays.count
        var candidates: [StarterPlan] = []
        switch profile.modality {
        case .gym:
            for (labels, rationale) in gymSplits(days) {
                candidates.append(build(labels: labels, rationale: rationale, weekdays: weekdays, profile: profile,
                                        catalog: catalog))
            }
        case .home:
            for (labels, rationale) in homeSplits(weekdays) {
                candidates.append(build(labels: labels, rationale: rationale, weekdays: weekdays, profile: profile,
                                        catalog: catalog))
            }
        case .classes:
            var plan = PlanDraft(name: "", source: .template,
                                 days: weekdays.map { PlanDraft.Day(weekday: $0, kind: .class) })
            pickClasses(&plan, rotation: classRotation, catalog: catalog)
            candidates.append(StarterPlan(draft: plan, rationale: .classesOnly(days: days),
                                          labels: Array(repeating: nil, count: days)))
        case .mixed:
            // More gym days first (strength keeps muscle), then more classes.
            var splits = [days - days / 2]
            if days >= 3, days / 2 != days - days / 2 { splits.append(days / 2) }
            for gymDays in splits where gymDays >= 1 && gymDays < days {
                candidates.append(mixed(gymDays: gymDays, weekdays: weekdays, profile: profile, catalog: catalog))
            }
            if candidates.isEmpty {
                candidates.append(build(labels: gymLabels(days), rationale: gymRationale(days), weekdays: weekdays,
                                        profile: profile, catalog: catalog))
            }
        }
        let limits = TrainingLimits(daysPerWeek: days, experience: profile.experience,
                                    sessionMinutes: profile.sessionMinutes)
        let first = candidates[0]
        let alternatives = candidates.dropFirst().filter {
            PlanValidator.validate($0.draft, limits: limits, catalog: catalog).isEmpty
        }
        return [first] + alternatives
    }

    /// Gym splits for a number of days, recommended first.
    static func gymSplits(_ days: Int) -> [([PlanDayLabel], PlanRationale)] {
        switch days {
        case ...1: [([.fullBodyA], .fullBody(days: 1))]
        case 2: [([.fullBodyA, .fullBodyB], .fullBody(days: 2)),
                 ([.upperA, .lowerA], .upperLowerDays(2))]
        case 3: [([.fullBodyA, .fullBodyB, .fullBodyC], .fullBody(days: 3)),
                 ([.upperA, .lowerA, .fullBodyB], .upperLowerFull(days: 3)),
                 ([.push, .pull, .legs], .pushPullLegs(days: 3))]
        case 4: [([.upperA, .lowerA, .upperB, .lowerB], .upperLower),
                 ([.push, .pull, .legs, .upperB], .pushPullLegs(days: 4))]
        case 5: [([.push, .pull, .legs, .upperB, .lowerB], .pushPullLegs(days: 5)),
                 ([.upperA, .lowerA, .upperB, .lowerB, .fullBodyB], .upperLowerFull(days: 5))]
        case 6: [([.push, .pull, .legs, .push, .pull, .legs], .pushPullLegs(days: 6)),
                 ([.upperA, .lowerA, .upperB, .lowerB, .upperA, .lowerA], .upperLowerDays(6))]
        default: [(gymLabels(days), gymRationale(days))]
        }
    }

    /// Home splits (dumbbells and bodyweight) for the chosen weekdays, recommended first.
    static func homeSplits(_ weekdays: [Int]) -> [([PlanDayLabel], PlanRationale)] {
        let days = weekdays.count
        let full: [PlanDayLabel] = [.homeFullA, .homeFullB, .homeFullC]
        let upperLower = alternating(weekdays, .homeUpper, .homeLower)
        switch days {
        case ...3:
            let fullBody = ([PlanDayLabel](full.prefix(max(days, 1))), PlanRationale.homeFullBody(days: max(days, 1)))
            return days >= 2 ? [fullBody, (upperLower, .homeUpperLower(days: days))] : [fullBody]
        default:
            return [(upperLower, .homeUpperLower(days: days))]
        }
    }

    /// Alternates two labels over the weekdays, and also across the week's end: with an odd count,
    /// Saturday would repeat Sunday's label, so it takes the other one when its own previous day is free.
    static func alternating(_ weekdays: [Int], _ a: PlanDayLabel, _ b: PlanDayLabel) -> [PlanDayLabel] {
        var labels = weekdays.indices.map { $0 % 2 == 0 ? a : b }
        if let last = weekdays.last, let first = weekdays.first, labels.count > 2,
           last == 7, first == 1, labels[labels.count - 1] == labels[0],
           weekdays[weekdays.count - 2] != 6 {
            labels[labels.count - 1] = labels[0] == a ? b : a
        }
        return labels
    }

    private static func build(labels: [PlanDayLabel], rationale: PlanRationale, weekdays: [Int], profile: Profile,
                              catalog: TrainingCatalog) -> StarterPlan {
        let planDays = zip(weekdays, labels).map { gymDay(weekday: $0, label: $1, profile: profile) }
        var plan = PlanDraft(name: "", source: .template, days: planDays)
        balanceVolume(&plan, experience: profile.experience, catalog: catalog)
        fitSessions(&plan, minutes: profile.sessionMinutes)
        return StarterPlan(draft: plan, rationale: rationale, labels: Array(labels.prefix(planDays.count)))
    }

    private static func mixed(gymDays: Int, weekdays: [Int], profile: Profile, catalog: TrainingCatalog) -> StarterPlan {
        let days = weekdays.count
        let classDays = days - gymDays
        let labels = gymLabels(gymDays)
        var planDays: [PlanDraft.Day] = []
        var dayLabels: [PlanDayLabel?] = []
        var gymIndex = 0, classIndex = 0
        // Alternate gym and class days, starting with the gym, so gym days are rarely back to back.
        for (index, weekday) in weekdays.enumerated() {
            if (index % 2 == 0 && gymIndex < gymDays) || classIndex >= classDays {
                planDays.append(gymDay(weekday: weekday, label: labels[gymIndex], profile: profile))
                dayLabels.append(labels[gymIndex])
                gymIndex += 1
            } else {
                planDays.append(.init(weekday: weekday, kind: .class))
                dayLabels.append(nil)
                classIndex += 1
            }
        }
        var plan = PlanDraft(name: "", source: .template, days: planDays)
        balanceVolume(&plan, experience: profile.experience, catalog: catalog)
        fitSessions(&plan, minutes: profile.sessionMinutes)
        pickClasses(&plan, rotation: mixedClassRotation, catalog: catalog)
        return StarterPlan(draft: plan, rationale: .mixed(gymDays: gymDays, classDays: classDays), labels: dayLabels)
    }

    /// Fills class days from the rotation, skipping a class that would train a muscle hard right next to
    /// another hard day (Saturday is next to Sunday). Light classes always fit.
    private static func pickClasses(_ plan: inout PlanDraft, rotation: [String], catalog: TrainingCatalog) {
        var next = 0
        for index in plan.days.indices where plan.days[index].kind == .class && plan.days[index].classId == nil {
            let weekday = plan.days[index].weekday
            let neighbours = Set([weekday == 1 ? 7 : weekday - 1, weekday == 7 ? 1 : weekday + 1])
            func conflicts(_ id: String) -> Bool {
                var day = plan.days[index]
                day.classId = id
                let hard = WeeklyVolume.hardGroups(of: day, catalog: catalog)
                guard !hard.isEmpty else { return false }
                return plan.days.contains { other in
                    neighbours.contains(other.weekday)
                        && !WeeklyVolume.hardGroups(of: other, catalog: catalog).isDisjoint(with: hard)
                }
            }
            let ordered = (0..<rotation.count).map { rotation[(next + $0) % rotation.count] }
            let choice = ordered.first { !conflicts($0) } ?? "yoga"
            plan.days[index].classId = choice
            next = ((rotation.firstIndex(of: choice) ?? next) + 1) % rotation.count
        }
    }

    /// Adds or removes one set at a time (2–5 sets per exercise) until every major group is within the
    /// weekly range of SPEC §19.2: above the minimum counting secondary half, at most 20 primary sets.
    private static func balanceVolume(_ plan: inout PlanDraft, experience: TrainingExperience,
                                      catalog: TrainingCatalog) {
        guard plan.days.contains(where: { $0.kind == .gym }) else { return }
        let minimum = Double(PlanValidator.minWeeklySets(experience))
        let maximum = Double(PlanValidator.maxWeeklySets)
        func primaryGroups(_ id: String) -> Set<MuscleGroup> {
            Set(catalog.exercises[id]?.primary.map(\.group) ?? [])
        }
        func positions(training group: MuscleGroup) -> [(Int, Int)] {
            plan.days.indices.flatMap { d in
                plan.days[d].items.indices.compactMap { i in
                    primaryGroups(plan.days[d].items[i].exerciseId).contains(group) ? (d, i) : nil
                }
            }
        }
        for group in MuscleGroup.major {
            var guardCount = 0
            while (WeeklyVolume.weekly(plan, catalog: catalog, secondaryWeight: 0)[group] ?? 0) > maximum,
                  guardCount < 100 {
                guardCount += 1
                // Take a set from the exercise with the most sets (the last one on ties).
                let candidates = positions(training: group).filter { plan.days[$0.0].items[$0.1].sets > 2 }
                guard let (d, i) = candidates.max(by: { plan.days[$0.0].items[$0.1].sets
                                                        <= plan.days[$1.0].items[$1.1].sets }) else { break }
                plan.days[d].items[i].sets -= 1
            }
            while (WeeklyVolume.weekly(plan, catalog: catalog)[group] ?? 0) < minimum, guardCount < 100 {
                guardCount += 1
                // Give a set to the exercise with the fewest sets (the first one on ties).
                let candidates = positions(training: group).filter { plan.days[$0.0].items[$0.1].sets < 5 }
                guard let (d, i) = candidates.min(by: { plan.days[$0.0].items[$0.1].sets
                                                        < plan.days[$1.0].items[$1.1].sets }) else { break }
                plan.days[d].items[i].sets += 1
            }
        }
    }

    /// Drops exercises from the end of a session that runs longer than the owner's session, keeping three.
    private static func fitSessions(_ plan: inout PlanDraft, minutes: Int) {
        for index in plan.days.indices where plan.days[index].kind == .gym {
            while WeeklyVolume.minutes(of: plan.days[index]) > minutes, plan.days[index].items.count > 3 {
                plan.days[index].items.removeLast()
            }
        }
    }

    static func gymLabels(_ days: Int) -> [PlanDayLabel] {
        switch days {
        case ...0: []
        case 1: [.fullBodyA]
        case 2: [.fullBodyA, .fullBodyB]
        case 3: [.fullBodyA, .fullBodyB, .fullBodyC]
        case 4: [.upperA, .lowerA, .upperB, .lowerB]
        case 5: [.push, .pull, .legs, .upperB, .lowerB]
        case 6: [.push, .pull, .legs, .push, .pull, .legs]
        default: [.push, .pull, .legs, .upperA, .lowerA, .upperB, .lowerB]
        }
    }

    private static func gymRationale(_ days: Int) -> PlanRationale {
        switch days {
        case ...3: .fullBody(days: days)
        case 4: .upperLower
        default: .pushPullLegs(days: days)
        }
    }

    /// Sets, rep range and rest by experience (SPEC §19.2).
    static func prescription(compound: Bool, experience: TrainingExperience)
        -> (sets: Int, repsMin: Int, reps: Int, rest: Int) {
        switch (experience, compound) {
        case (.new, true): (3, 8, 12, 120)
        case (.new, false): (2, 10, 15, 60)
        case (.some, true): (3, 6, 10, 150)
        case (.some, false): (3, 10, 15, 75)
        case (.experienced, true): (4, 6, 10, 150)
        case (.experienced, false): (3, 10, 15, 75)
        }
    }

    private static func gymDay(weekday: Int, label: PlanDayLabel, profile: Profile) -> PlanDraft.Day {
        let items = (templates[label] ?? []).map { slot -> PlanDraft.Item in
            let p = prescription(compound: slot.compound, experience: profile.experience)
            return .init(exerciseId: slot.id, sets: p.sets, repsMin: p.repsMin, reps: p.reps, restSeconds: p.rest)
        }
        return PlanDraft.Day(weekday: weekday, kind: .gym, items: items)
    }
}
