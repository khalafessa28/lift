import SwiftUI

/// Names and sentences for the training types (the Engine returns enums; the UI localizes them).
extension MuscleGroup {
    var title: LocalizedStringResource {
        switch self {
        case .chest: "Chest"
        case .back: "Back muscles"
        case .shoulders: "Shoulders"
        case .quads: "Front thighs"
        case .hamstrings: "Back thighs"
        case .glutes: "Glutes"
        case .lowerBack: "Lower back"
        case .arms: "Arms"
        case .core: "Core"
        case .calves: "Calves"
        }
    }
}

extension Muscle {
    var title: LocalizedStringResource {
        switch self {
        case .abdominals: "Abs"
        case .abductors: "Outer hips"
        case .adductors: "Inner thighs"
        case .biceps: "Biceps"
        case .calves: "Calves"
        case .chest: "Chest"
        case .forearms: "Forearms"
        case .glutes: "Glutes"
        case .hamstrings: "Back thighs"
        case .lats: "Lats"
        case .lowerBack: "Lower back"
        case .middleBack: "Middle back"
        case .neck: "Neck"
        case .quadriceps: "Front thighs"
        case .shoulders: "Shoulders"
        case .traps: "Traps"
        case .triceps: "Triceps"
        }
    }
}

extension Equipment {
    var title: LocalizedStringResource {
        switch self {
        case .barbell: "Barbell"
        case .dumbbell: "Dumbbells"
        case .cable: "Cable"
        case .machine: "Machine"
        case .kettlebells: "Kettlebell"
        case .bands: "Bands"
        case .bodyOnly: "Bodyweight"
        case .ezBar: "EZ bar"
        case .other: "Other"
        }
    }

    var symbol: String {
        switch self {
        case .barbell, .ezBar: "figure.strengthtraining.traditional"
        case .dumbbell, .kettlebells: "dumbbell"
        case .cable, .bands: "cable.connector"
        case .machine: "gearshape.2"
        case .bodyOnly: "figure.core.training"
        case .other: "circle.dashed"
        }
    }
}

extension ClassIntensity {
    var title: LocalizedStringResource {
        switch self {
        case .light: "Light"
        case .moderate: "Moderate"
        case .hard: "Hard"
        }
    }

    @MainActor var tint: Color {
        switch self {
        case .light: Theme.mint
        case .moderate: Theme.sky
        case .hard: Theme.amber
        }
    }
}

extension PlanDayKind {
    var title: LocalizedStringResource {
        switch self {
        case .gym: "Gym"
        case .class: "Class"
        case .cardio: "Cardio"
        case .rest: "Rest"
        }
    }

    var symbol: String {
        switch self {
        case .gym: "dumbbell.fill"
        case .class: "figure.mixed.cardio"
        case .cardio: "figure.run"
        case .rest: "moon.zzz"
        }
    }
}

extension TrainingModality {
    var title: LocalizedStringResource {
        switch self {
        case .gym: "Gym (machines & weights)"
        case .home: "Home (dumbbells & bodyweight)"
        case .classes: "Group classes"
        case .mixed: "Gym + classes"
        }
    }
}

extension TrainingGoal {
    var title: LocalizedStringResource {
        switch self {
        case .recomposition: "Build muscle and lose fat"
        case .fatLoss: "Lose fat"
        case .muscleGain: "Build muscle"
        case .fitness: "General fitness"
        }
    }

    /// The training goal that matches the nutrition goal.
    init(_ nutrition: NutritionGoal) {
        switch nutrition {
        case .fatLoss: self = .fatLoss
        case .muscleGain: self = .muscleGain
        case .maintain: self = .fitness
        case .recomposition: self = .recomposition
        }
    }
}

extension TrainingExperience {
    var title: LocalizedStringResource {
        switch self {
        case .new: "New to the gym"
        case .some: "Some experience"
        case .experienced: "Experienced"
        }
    }
}

extension PlanDayLabel {
    var title: String {
        switch self {
        case .fullBodyA: String(localized: "Full body A")
        case .fullBodyB: String(localized: "Full body B")
        case .fullBodyC: String(localized: "Full body C")
        case .upperA: String(localized: "Upper body A")
        case .upperB: String(localized: "Upper body B")
        case .lowerA: String(localized: "Lower body A")
        case .lowerB: String(localized: "Lower body B")
        case .push: String(localized: "Push: chest, shoulders, triceps")
        case .pull: String(localized: "Pull: back, biceps")
        case .legs: String(localized: "Legs & glutes")
        case .homeFullA: String(localized: "Home full body A")
        case .homeFullB: String(localized: "Home full body B")
        case .homeFullC: String(localized: "Home full body C")
        case .homeUpper: String(localized: "Home upper body")
        case .homeLower: String(localized: "Home lower body")
        }
    }
}

extension PlanRationale {
    /// Saved as the plan's name, so the name and the "why" follow the phone's language later.
    var token: String {
        switch self {
        case .fullBody(let days): "template:fullBody:\(days)"
        case .upperLower: "template:upperLower"
        case .upperLowerDays(let days): "template:upperLowerDays:\(days)"
        case .upperLowerFull(let days): "template:upperLowerFull:\(days)"
        case .homeFullBody(let days): "template:homeFullBody:\(days)"
        case .homeUpperLower(let days): "template:homeUpperLower:\(days)"
        case .pushPullLegs(let days): "template:pushPullLegs:\(days)"
        case .classesOnly(let days): "template:classes:\(days)"
        case .mixed(let gym, let classes): "template:mixed:\(gym):\(classes)"
        }
    }

    init?(token: String) {
        let parts = token.split(separator: ":").map(String.init)
        guard parts.count >= 2, parts[0] == "template" else { return nil }
        let numbers = parts.dropFirst(2).compactMap { Int($0) }
        switch (parts[1], numbers.count) {
        case ("fullBody", 1): self = .fullBody(days: numbers[0])
        case ("upperLower", 0): self = .upperLower
        case ("upperLowerDays", 1): self = .upperLowerDays(numbers[0])
        case ("upperLowerFull", 1): self = .upperLowerFull(days: numbers[0])
        case ("homeFullBody", 1): self = .homeFullBody(days: numbers[0])
        case ("homeUpperLower", 1): self = .homeUpperLower(days: numbers[0])
        case ("pushPullLegs", 1): self = .pushPullLegs(days: numbers[0])
        case ("classes", 1): self = .classesOnly(days: numbers[0])
        case ("mixed", 2): self = .mixed(gymDays: numbers[0], classDays: numbers[1])
        default: return nil
        }
    }

    var name: String {
        switch self {
        case .fullBody(let days): String(localized: "Full body, \(days.text) days")
        case .upperLower: String(localized: "Upper / lower")
        case .upperLowerDays(let days): String(localized: "Upper / lower, \(days.text) days")
        case .upperLowerFull(let days): String(localized: "Upper / lower + full body, \(days.text) days")
        case .homeFullBody(let days): String(localized: "Home full body, \(days.text) days")
        case .homeUpperLower(let days): String(localized: "Home upper / lower, \(days.text) days")
        case .pushPullLegs(let days): String(localized: "Push / pull / legs, \(days.text) days")
        case .classesOnly: String(localized: "Group classes")
        case .mixed: String(localized: "Gym + classes")
        }
    }

    var text: String {
        switch self {
        case .fullBody:
            String(localized: "With few days, training the whole body each session works every muscle often enough to grow while fat comes down.")
        case .upperLower:
            String(localized: "Four days split into upper and lower body: each muscle is trained twice a week with a rest day in between.")
        case .upperLowerDays:
            String(localized: "Upper and lower body on alternating days: each session is shorter and focused, and the muscles of one half rest while the other trains.")
        case .upperLowerFull:
            String(localized: "An upper day, a lower day and a full-body day: a middle ground between full body and a split, with every muscle trained at least twice.")
        case .homeFullBody:
            String(localized: "For home with a pair of dumbbells: every session trains the whole body, so each muscle is worked often enough without machines.")
        case .homeUpperLower:
            String(localized: "For home with a pair of dumbbells: upper and lower body alternate, so you can train on more days in a row.")
        case .pushPullLegs:
            String(localized: "Pushing, pulling and legs on separate days, so each session goes deeper while the other muscles recover.")
        case .classesOnly:
            String(localized: "Classes picked so hard sessions are never back to back. Adding two short strength sessions later would help keep muscle.")
        case .mixed(let gym, let classes):
            String(localized: "\(gym.text) gym days for strength and \(classes.text) class days for energy burn, alternating so muscles recover.")
        }
    }
}

extension PlanIssue {
    var text: String {
        switch self {
        case .unknownExercise(let id):
            String(localized: "“\(id)” is not in the exercise library.")
        case .unknownClass(let id):
            String(localized: "The class “\(id)” is not in the catalogue.")
        case .invalidItem(let id):
            String(localized: "Check the sets and reps of “\(id)”.")
        case .dayCount(let planned, let expected):
            String(localized: "\(planned.text) training days, but the profile says \(expected.text).")
        case .weekdayTwice(let weekday):
            String(localized: "Two gym sessions on \(TrainingText.weekdayName(weekday)).")
        case .lowVolume(let group, let sets, let minimum):
            String(localized: "\(String(localized: group.title)): \(sets.decimals(1)) sets a week, below \(minimum.text).")
        case .highVolume(let group, let sets, let maximum):
            String(localized: "\(String(localized: group.title)): \(sets.decimals(1)) sets a week, above \(maximum.text).")
        case .consecutiveHard(let group, let first, let second):
            String(localized: "\(String(localized: group.title)) is trained hard on \(TrainingText.weekdayName(first)) and again on \(TrainingText.weekdayName(second)).")
        case .sessionTooLong(let weekday, let minutes, let limit):
            String(localized: "\(TrainingText.weekdayName(weekday)) takes about \(minutes.text) min, more than \(limit.text).")
        }
    }
}

enum TrainingText {
    /// Weekday name for a `Calendar` weekday number (1 = Sunday), in the phone's language.
    static func weekdayName(_ weekday: Int, short: Bool = false) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: L10n.languageCode)
        let names = short ? calendar.shortStandaloneWeekdaySymbols : calendar.standaloneWeekdaySymbols
        return names[(weekday - 1 + 7) % 7]
    }

    /// Weekdays in the phone's week order (e.g. Sunday first, or Saturday first).
    static var orderedWeekdays: [Int] {
        let first = L10n.calendar.firstWeekday
        return (0..<7).map { (first - 1 + $0) % 7 + 1 }
    }

    /// The title shown for a plan day: a template label, its own title, the class name, or the kind.
    static func title(of day: PlanDay, library: ExerciseLibrary) -> String {
        dayTitle(day.title, kind: day.kind, classId: day.classId, library: library)
    }

    static func title(of day: PlanDraft.Day, library: ExerciseLibrary) -> String {
        dayTitle(day.title, kind: day.kind, classId: day.classId, library: library)
    }

    private static func dayTitle(_ title: String, kind: PlanDayKind, classId: String?, library: ExerciseLibrary) -> String {
        if let label = PlanDayLabel(rawValue: title) { return label.title }
        if !title.isEmpty { return title }
        if kind == .class, let c = library.gymClass(id: classId) { return c.name(arabic: L10n.isArabic) }
        return String(localized: kind.title)
    }

    /// A plan's name and "why": localized for template plans, as written for the others.
    static func name(of plan: TrainingPlan) -> String {
        PlanRationale(token: plan.name)?.name ?? plan.name
    }

    static func rationale(of plan: TrainingPlan) -> String {
        PlanRationale(token: plan.name)?.text ?? plan.rationale
    }

    static func exerciseName(_ id: String, library: ExerciseLibrary) -> String {
        library.exercise(id: id)?.name(arabic: L10n.isArabic) ?? id
    }

    /// "3 × 8–12".
    static func prescription(sets: Int, repsMin: Int, reps: Int) -> String {
        repsMin == reps ? "\(sets.text) × \(reps.text)" : "\(sets.text) × \(repsMin.text)–\(reps.text)"
    }

    /// Major groups a day works (primary sets), most first.
    static func focus(of day: PlanDraft.Day, catalog: TrainingCatalog) -> [MuscleGroup] {
        WeeklyVolume.load(of: day, catalog: catalog, secondaryWeight: 0)
            .sorted { $0.value > $1.value || ($0.value == $1.value && $0.key.rawValue < $1.key.rawValue) }
            .map(\.key)
    }
}

extension CheckInStatus {
    var title: LocalizedStringResource {
        switch self {
        case .done: "Done"
        case .partial: "Partly done"
        case .missed: "Missed"
        }
    }

    var symbol: String {
        switch self {
        case .done: "checkmark.circle.fill"
        case .partial: "circle.lefthalf.filled"
        case .missed: "xmark.circle"
        }
    }
}

/// Soreness 0–3 as words (SPEC §19.4).
enum SorenessText {
    static func title(_ level: Int) -> LocalizedStringResource {
        switch level {
        case ..<1: "None"
        case 1: "Light"
        case 2: "Moderate"
        default: "High"
        }
    }
}

/// Recovery advice as text (SPEC §19.4).
extension RecoveryAdvice {
    var symbol: String {
        switch self {
        case .postWorkout: "bed.double.fill"
        case .sameMuscleNoRest: "exclamationmark.arrow.triangle.2.circlepath"
        case .shortSleepBeforeHard: "moon.haze"
        case .highSorenessRepeat: "bandage"
        }
    }

    var title: String {
        switch self {
        case .postWorkout: String(localized: "Recovery starts now")
        case .sameMuscleNoRest: String(localized: "Same muscles tomorrow")
        case .shortSleepBeforeHard: String(localized: "Short night")
        case .highSorenessRepeat: String(localized: "Sore two sessions in a row")
        }
    }

    var text: String {
        switch self {
        case .postWorkout(let protein?) where protein > 0:
            String(localized: "Protein left today: \(protein.text) g. Aim for 7–9 hours of sleep tonight.")
        case .postWorkout(.some):
            String(localized: "Today's protein is covered. Aim for 7–9 hours of sleep tonight.")
        case .postWorkout(nil):
            String(localized: "Have a protein-rich meal and aim for 7–9 hours of sleep tonight.")
        case .sameMuscleNoRest(let groups):
            String(localized: "Tomorrow trains \(groups.map { String(localized: $0.title) }.formatted(.list(type: .and).locale(L10n.locale))) hard again with no rest day between. Go lighter tomorrow or swap the two days.")
        case .shortSleepBeforeHard(let hours):
            String(localized: "Last night's sleep: about \(hours.formatted(.number.precision(.fractionLength(0...1)).locale(L10n.locale))) h. Today's session is hard: cut the sets by a third or choose a lighter session.")
        case .highSorenessRepeat:
            String(localized: "Soreness was high on the last two check-ins. Add an extra rest day before training those muscles again.")
        }
    }
}

extension WarmupMove {
    var title: LocalizedStringResource {
        switch self {
        case .lightCardio: "Light cardio"
        case .armCircles: "Arm circles"
        case .inclinePushUps: "Easy push-ups on a bench"
        case .catCow: "Cat–cow"
        case .bodyweightSquats: "Bodyweight squats"
        case .hipCircles: "Hip circles"
        case .legSwings: "Leg swings"
        }
    }

    /// How much: minutes for cardio, repetitions for the moves.
    var amount: String {
        switch self {
        case .lightCardio: String(localized: "\(Warmup.cardioMinutes.text) min, easy pace")
        case .armCircles, .hipCircles: String(localized: "\(Warmup.moveReps.text) each way")
        case .legSwings: String(localized: "\(Warmup.moveReps.text) each leg")
        case .inclinePushUps, .catCow, .bodyweightSquats: String(localized: "× \(Warmup.moveReps.text)")
        }
    }

    var symbol: String {
        switch self {
        case .lightCardio: "figure.walk"
        case .armCircles: "arrow.trianglehead.2.clockwise.rotate.90"
        case .inclinePushUps: "figure.strengthtraining.functional"
        case .catCow: "figure.flexibility"
        case .bodyweightSquats: "figure.cross.training"
        case .hipCircles: "figure.cooldown"
        case .legSwings: "figure.step.training"
        }
    }
}

extension RecordKind {
    var title: LocalizedStringResource {
        switch self {
        case .heaviest: "Heaviest weight"
        case .repsAtWeight: "Most reps at this weight"
        case .estimatedMax: "Best estimated max"
        }
    }
}

extension SetKind {
    var title: LocalizedStringResource {
        switch self {
        case .warmup: "Warm-up"
        case .working: "Working set"
        case .drop: "Drop set"
        case .extra: "Extra set"
        }
    }
}

extension TrainingText {
    /// "62.5 kg × 11, 10, 9", or "× 8, 8, 8" when the weight is open.
    static func target(_ p: Prescription, unit: WeightUnit) -> String {
        let reps = p.reps.map(\.text).joined(separator: L10n.isArabic ? "، " : ", ")
        guard let kg = p.weight else { return "× \(reps)" }
        return "\(unit.fromKg(kg).decimals(1)) \(String(localized: unit.title)) × \(reps)"
    }

    /// The "why this number?" line under a target (SPEC §5.5).
    static func reason(_ r: ProgressionReason, unit: WeightUnit) -> String {
        func w(_ kg: Double) -> String { "\(unit.fromKg(kg).decimals(1)) \(String(localized: unit.title))" }
        switch r {
        case .firstTime:
            return String(localized: "First time: pick a weight you can lift for every rep with good form, stopping one or two reps short of failure.")
        case .noWeightYet:
            return String(localized: "No weight was logged last time — enter what you lift so the next target can be worked out.")
        case .planChanged:
            return String(localized: "Plan changed — starting from your new target at the same weight.")
        case .addWeight(let step):
            return String(localized: "Every set reached the top of the range last time — +\(w(step)), reps back to the bottom.")
        case .addReps:
            return String(localized: "Same weight; aim for one more rep per set than last time.")
        case .hold(let stalls):
            return String(localized: "Sessions without progress: \(stalls.text) of \(Progression.stallsBeforeDeload.text) — same weight, beat your best. At \(Progression.stallsBeforeDeload.text) the weight drops a little.")
        case .deload(let from, let to):
            return String(localized: "Stuck \(Progression.stallsBeforeDeload.text) sessions in a row at \(w(from)) — back off to \(w(to)) and build up again.")
        case .bodyweightAddRep:
            return String(localized: "Aim for one more rep per set than last time.")
        case .bodyweightAddSet(let sets):
            return String(localized: "Every set at the top of the range — one more set (\(sets.text) now), reps back to the bottom.")
        case .bodyweightMaxed:
            return String(localized: "\(Progression.maxBodyweightSets.text) sets at the top of the range — time to add weight or a harder variation.")
        }
    }
}
