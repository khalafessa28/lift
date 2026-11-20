import Foundation

/// What the validator found in a plan (SPEC §19.2). Flags, not blocks: the owner can still accept the plan.
enum PlanIssue: Equatable, Sendable, Hashable {
    case unknownExercise(String)
    case unknownClass(String)
    /// Sets below 1, or a rep range that is empty or reversed.
    case invalidItem(String)
    case dayCount(planned: Int, expected: Int)
    case weekdayTwice(Int)
    case lowVolume(MuscleGroup, sets: Double, minimum: Int)
    case highVolume(MuscleGroup, sets: Double, maximum: Int)
    /// The same major group trained hard on two days in a row (weekdays as `Calendar` numbers).
    case consecutiveHard(MuscleGroup, firstWeekday: Int, secondWeekday: Int)
    case sessionTooLong(weekday: Int, minutes: Int, limit: Int)
}

struct TrainingLimits: Equatable, Sendable {
    var daysPerWeek: Int
    var experience: TrainingExperience
    var sessionMinutes: Int
}

enum PlanValidator {
    static let maxWeeklySets = 20

    static func minWeeklySets(_ experience: TrainingExperience) -> Int {
        experience == .new ? 6 : 10
    }

    static func validate(_ plan: PlanDraft, limits: TrainingLimits, catalog: TrainingCatalog) -> [PlanIssue] {
        var issues: [PlanIssue] = []

        for day in plan.days {
            for item in day.items {
                if catalog.exercises[item.exerciseId] == nil {
                    issues.append(.unknownExercise(item.exerciseId))
                } else if item.sets < 1 || item.repsMin < 1 || item.reps < item.repsMin {
                    issues.append(.invalidItem(item.exerciseId))
                }
            }
            if day.kind == .class, let id = day.classId, catalog.classes[id] == nil {
                issues.append(.unknownClass(id))
            }
        }

        let training = plan.trainingDays
        let trainingWeekdays = Set(training.map(\.weekday))
        if trainingWeekdays.count != limits.daysPerWeek {
            issues.append(.dayCount(planned: trainingWeekdays.count, expected: limits.daysPerWeek))
        }
        let gymByWeekday = Dictionary(grouping: plan.days.filter { $0.kind == .gym }, by: \.weekday)
        for (weekday, days) in gymByWeekday.sorted(by: { $0.key < $1.key }) where days.count > 1 {
            issues.append(.weekdayTwice(weekday))
        }

        if training.contains(where: { $0.kind == .gym }) {
            let withSecondary = WeeklyVolume.weekly(plan, catalog: catalog)
            let primary = WeeklyVolume.weekly(plan, catalog: catalog, secondaryWeight: 0)
            let minimum = minWeeklySets(limits.experience)
            for group in MuscleGroup.major {
                let low = withSecondary[group] ?? 0
                let high = primary[group] ?? 0
                if low < Double(minimum) {
                    issues.append(.lowVolume(group, sets: low, minimum: minimum))
                } else if high > Double(maxWeeklySets) {
                    issues.append(.highVolume(group, sets: high, maximum: maxWeeklySets))
                }
            }
        }

        // Hard groups per weekday; Saturday (7) is followed by Sunday (1).
        var hardByWeekday: [Int: Set<MuscleGroup>] = [:]
        for day in training {
            hardByWeekday[day.weekday, default: []].formUnion(WeeklyVolume.hardGroups(of: day, catalog: catalog))
        }
        for weekday in 1...7 {
            let next = weekday == 7 ? 1 : weekday + 1
            guard let today = hardByWeekday[weekday], let tomorrow = hardByWeekday[next] else { continue }
            for group in MuscleGroup.major where today.contains(group) && tomorrow.contains(group) {
                issues.append(.consecutiveHard(group, firstWeekday: weekday, secondWeekday: next))
            }
        }

        for day in plan.days where day.kind == .gym {
            let minutes = WeeklyVolume.minutes(of: day)
            if minutes > limits.sessionMinutes {
                issues.append(.sessionTooLong(weekday: day.weekday, minutes: minutes, limit: limits.sessionMinutes))
            }
        }
        return issues
    }
}
