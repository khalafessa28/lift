import Foundation
import Testing
@testable import Lift

@Suite("Training plans — SPEC §19.2")
struct TrainingPlanTests {
    let catalog = try! ExerciseLibrary.loadBundled().catalog

    func limits(_ days: Int, _ experience: TrainingExperience = .some, minutes: Int = 90) -> TrainingLimits {
        TrainingLimits(daysPerWeek: days, experience: experience, sessionMinutes: minutes)
    }

    func item(_ id: String, sets: Int = 3, rest: Int = 90) -> PlanDraft.Item {
        .init(exerciseId: id, sets: sets, repsMin: 8, reps: 12, restSeconds: rest)
    }

    // MARK: Volume

    @Test func primaryCountsFullSecondaryHalf() {
        let day = PlanDraft.Day(weekday: 1, kind: .gym, items: [item("Barbell_Bench_Press_-_Medium_Grip", sets: 4)])
        let load = WeeklyVolume.load(of: day, catalog: catalog)
        #expect(load[.chest] == 4)
        #expect(load[.shoulders] == 2)
        #expect(load[.arms] == 2)
    }

    @Test func classesCountByIntensity() {
        let spin = PlanDraft.Day(weekday: 1, kind: .class, classId: "spinning")
        let yoga = PlanDraft.Day(weekday: 2, kind: .class, classId: "yoga")
        let pump = PlanDraft.Day(weekday: 3, kind: .class, classId: "bodypump")
        #expect(WeeklyVolume.load(of: spin, catalog: catalog)[.quads] == 4)
        #expect(WeeklyVolume.load(of: yoga, catalog: catalog).isEmpty)
        #expect(WeeklyVolume.load(of: pump, catalog: catalog)[.chest] == 2)
        #expect(WeeklyVolume.hardGroups(of: spin, catalog: catalog).contains(.quads))
        #expect(WeeklyVolume.hardGroups(of: pump, catalog: catalog).isEmpty)
    }

    @Test func sessionMinutesAreWorkPlusRest() {
        let day = PlanDraft.Day(weekday: 1, kind: .gym, items: [item("Leg_Press", sets: 3, rest: 80)])
        #expect(WeeklyVolume.minutes(of: day) == 6)
    }

    // MARK: Validator

    @Test func flagsUnknownExerciseAndClassAndBadItems() {
        let plan = PlanDraft(name: "", source: .ai, days: [
            .init(weekday: 1, kind: .gym, items: [item("Made_Up"), .init(exerciseId: "Leg_Press", sets: 0, repsMin: 8,
                                                                           reps: 12, restSeconds: 60),
                                                  .init(exerciseId: "Plank", sets: 3, repsMin: 12, reps: 8,
                                                        restSeconds: 60)]),
            .init(weekday: 3, kind: .class, classId: "trampoline"),
        ])
        let issues = PlanValidator.validate(plan, limits: limits(2), catalog: catalog)
        #expect(issues.contains(.unknownExercise("Made_Up")))
        #expect(issues.contains(.invalidItem("Leg_Press")))
        #expect(issues.contains(.invalidItem("Plank")))
        #expect(issues.contains(.unknownClass("trampoline")))
    }

    @Test func flagsDayCountAndDoubleGymDays() {
        let plan = PlanDraft(name: "", source: .ai, days: [
            .init(weekday: 1, kind: .gym, items: [item("Leg_Press")]),
            .init(weekday: 1, kind: .gym, items: [item("Pushups")]),
            .init(weekday: 4, kind: .rest),
        ])
        let issues = PlanValidator.validate(plan, limits: limits(3), catalog: catalog)
        #expect(issues.contains(.dayCount(planned: 1, expected: 3)))
        #expect(issues.contains(.weekdayTwice(1)))
    }

    @Test func flagsLowAndHighVolumeByExperience() {
        let heavyChest = PlanDraft(name: "", source: .manual, days: [
            .init(weekday: 1, kind: .gym, items: [item("Barbell_Bench_Press_-_Medium_Grip", sets: 12),
                                                  item("Butterfly", sets: 10)]),
        ])
        let issues = PlanValidator.validate(heavyChest, limits: limits(1), catalog: catalog)
        #expect(issues.contains(.highVolume(.chest, sets: 22, maximum: 20)))
        #expect(issues.contains(.lowVolume(.quads, sets: 0, minimum: 10)))
        let newbie = PlanValidator.validate(heavyChest, limits: limits(1, .new), catalog: catalog)
        #expect(newbie.contains(.lowVolume(.quads, sets: 0, minimum: 6)))
    }

    @Test func classOnlyPlansSkipVolumeChecks() {
        let plan = PlanDraft(name: "", source: .template, days: [
            .init(weekday: 1, kind: .class, classId: "yoga"),
            .init(weekday: 3, kind: .class, classId: "pilates"),
        ])
        #expect(PlanValidator.validate(plan, limits: limits(2), catalog: catalog).isEmpty)
    }

    @Test func flagsTheSameMuscleHardOnConsecutiveDaysIncludingSaturdayToSunday() {
        let legs = [item("Barbell_Squat", sets: 4)]
        let plan = PlanDraft(name: "", source: .ai, days: [
            .init(weekday: 7, kind: .gym, items: legs),
            .init(weekday: 1, kind: .class, classId: "spinning"),
        ])
        let issues = PlanValidator.validate(plan, limits: limits(2), catalog: catalog)
        #expect(issues.contains(.consecutiveHard(.quads, firstWeekday: 7, secondWeekday: 1)))
    }

    @Test func flagsLongSessions() {
        let plan = PlanDraft(name: "", source: .ai, days: [
            .init(weekday: 1, kind: .gym, items: Array(repeating: item("Leg_Press", sets: 5, rest: 180), count: 3)),
        ])
        let issues = PlanValidator.validate(plan, limits: limits(1, minutes: 45), catalog: catalog)
        #expect(issues.contains(.sessionTooLong(weekday: 1, minutes: 55, limit: 45)))
    }

    // MARK: Templates

    @Test func everyTemplateExerciseIsInTheLibrary() {
        for id in StarterPlans.exerciseIds { #expect(catalog.exercises[id] != nil, "\(id)") }
        for id in StarterPlans.classRotation + StarterPlans.mixedClassRotation {
            #expect(catalog.classes[id] != nil, "\(id)")
        }
    }

    @Test func splitFollowsTheNumberOfDays() {
        func rationale(_ days: Int) -> PlanRationale {
            StarterPlans.plan(for: .init(daysPerWeek: days, modality: .gym, experience: .some), catalog: catalog).rationale
        }
        #expect(rationale(2) == .fullBody(days: 2))
        #expect(rationale(3) == .fullBody(days: 3))
        #expect(rationale(4) == .upperLower)
        #expect(rationale(5) == .pushPullLegs(days: 5))
        #expect(rationale(6) == .pushPullLegs(days: 6))
    }

    /// Every gym template, for every experience, fits the owner's days, spreads its days out and never
    /// trains a major muscle hard two days in a row. Volume may fall short only with 1–2 days a week.
    @Test(arguments: [1, 2, 3, 4, 5, 6], [TrainingExperience.new, .some, .experienced])
    func gymTemplatesPassTheValidator(days: Int, experience: TrainingExperience) {
        let profile = StarterPlans.Profile(daysPerWeek: days, modality: .gym, experience: experience, sessionMinutes: 90)
        let starter = StarterPlans.plan(for: profile, catalog: catalog)
        #expect(starter.labels.count == starter.draft.days.count)
        let issues = PlanValidator.validate(starter.draft, limits: limits(days, experience), catalog: catalog)
        let structural = issues.filter {
            if case .lowVolume = $0 { return false }
            return true
        }
        #expect(structural.isEmpty, "\(days) days \(experience): \(structural)")
        if days >= 3 {
            #expect(issues.isEmpty, "\(days) days \(experience): \(issues)")
        }
    }

    @Test(arguments: [2, 3, 4, 5, 6])
    func mixedAndClassPlansHaveTheRightDays(days: Int) {
        for modality in [TrainingModality.classes, .mixed] {
            let starter = StarterPlans.plan(for: .init(daysPerWeek: days, modality: modality, experience: .new),
                                           catalog: catalog)
            #expect(Set(starter.draft.trainingDays.map(\.weekday)).count == days)
            let classes = starter.draft.days.filter { $0.kind == .class }.count
            #expect(classes == (modality == .classes ? days : days / 2))
            let issues = PlanValidator.validate(starter.draft, limits: limits(days, .new), catalog: catalog)
            #expect(starter.draft.days.allSatisfy { $0.kind != .class || $0.classId != nil })
            #expect(!issues.contains { if case .consecutiveHard = $0 { true } else { false } },
                    "\(modality) \(days): \(issues)")
        }
    }

    /// Every option for every days × place × experience: the first is the recommended plan, alternatives
    /// pass the checker with no notes, home plans need only dumbbells and the floor.
    @Test(arguments: [1, 2, 3, 4, 5, 6], [TrainingModality.gym, .home, .mixed, .classes])
    func optionsSuitTheIntake(days: Int, modality: TrainingModality) {
        for experience in TrainingExperience.allCases {
            let profile = StarterPlans.Profile(daysPerWeek: days, modality: modality, experience: experience,
                                               sessionMinutes: 90)
            let options = StarterPlans.options(for: profile, catalog: catalog)
            #expect(!options.isEmpty)
            #expect(options[0] == StarterPlans.plan(for: profile, catalog: catalog))
            #expect(Set(options.map(\.rationale.token)).count == options.count, "duplicate options")
            for option in options {
                #expect(Set(option.draft.trainingDays.map(\.weekday)).count == days)
                #expect(option.labels.count == option.draft.days.count)
                #expect(PlanRationale(token: option.rationale.token) == option.rationale)
            }
            for option in options.dropFirst() {
                let issues = PlanValidator.validate(option.draft, limits: limits(days, experience), catalog: catalog)
                #expect(issues.isEmpty, "\(days) \(modality) \(experience) \(option.rationale): \(issues)")
            }
            if modality == .home {
                let ids = Set(options.flatMap { $0.draft.days.flatMap { $0.items.map(\.exerciseId) } })
                #expect(ids.isSubset(of: StarterPlans.homeExerciseIds))
                let structural = PlanValidator.validate(options[0].draft, limits: limits(days, experience),
                                                        catalog: catalog).filter {
                    if case .lowVolume = $0 { return false }
                    return true
                }
                #expect(structural.isEmpty, "home \(days) \(experience): \(structural)")
            }
        }
    }

    @Test func threeGymDaysOfferThreeSplits() {
        let options = StarterPlans.options(for: .init(daysPerWeek: 3, modality: .gym, experience: .some),
                                           catalog: catalog)
        #expect(options.map(\.rationale) == [.fullBody(days: 3), .upperLowerFull(days: 3), .pushPullLegs(days: 3)])
    }

    @Test func homeExercisesAreInTheLibraryAndNeedNoMachines() {
        let library = try! ExerciseLibrary.loadBundled()
        for id in StarterPlans.homeExerciseIds {
            let exercise = library.exercises.first { $0.id == id }
            #expect(exercise != nil, "\(id) missing")
            #expect([Equipment.dumbbell, .bodyOnly, .kettlebells].contains(exercise?.equipment ?? .other), "\(id)")
        }
    }

    @Test func preferredWeekdaysAreUsedAndSpread() {
        #expect(StarterPlans.weekdays(for: .init(daysPerWeek: 3, preferredWeekdays: [1, 2, 3, 4, 5, 6, 7],
                                                 modality: .gym, experience: .new)) == [1, 4, 7])
        #expect(StarterPlans.weekdays(for: .init(daysPerWeek: 3, preferredWeekdays: [7], modality: .gym,
                                                 experience: .new)) == [1, 3, 7])
        #expect(StarterPlans.weekdays(for: .init(daysPerWeek: 2, modality: .gym, experience: .new)) == [1, 4])
    }

    @Test func shortSessionsDropTrailingExercisesButKeepThree() {
        let profile = StarterPlans.Profile(daysPerWeek: 3, modality: .gym, experience: .experienced, sessionMinutes: 20)
        for day in StarterPlans.plan(for: profile, catalog: catalog).draft.days {
            #expect(day.items.count == 3)
            #expect(day.items.first?.exerciseId != nil)
        }
        let roomy = StarterPlans.plan(for: .init(daysPerWeek: 3, modality: .gym, experience: .new, sessionMinutes: 120),
                                     catalog: catalog)
        #expect(roomy.draft.days[0].items.count == 6)
    }
}

@Suite("Plan names follow the language")
struct PlanTokenTests {
    @Test(arguments: [PlanRationale.fullBody(days: 3), .upperLower, .pushPullLegs(days: 5), .classesOnly(days: 4),
                      .mixed(gymDays: 2, classDays: 2), .upperLowerDays(6), .upperLowerFull(days: 3),
                      .homeFullBody(days: 2), .homeUpperLower(days: 4)])
    func rationaleTokensRoundTrip(rationale: PlanRationale) {
        #expect(PlanRationale(token: rationale.token) == rationale)
    }

    @Test func freeTextIsNotAToken() {
        #expect(PlanRationale(token: "My own plan") == nil)
        #expect(PlanRationale(token: "template:unknown") == nil)
    }
}
