import Foundation

/// What the training rules need to know about exercises and classes, apart from the bundled library
/// (the Engine never reads the library directly).
struct TrainingCatalog: Sendable {
    struct Exercise: Sendable, Equatable {
        var primary: [Muscle]
        var secondary: [Muscle]
        var isCompound: Bool
        /// Needs no equipment: progresses in reps and sets, not weight (SPEC §5.4).
        var isBodyweight: Bool = false
    }

    struct GymClass: Sendable, Equatable {
        var intensity: ClassIntensity
        var muscles: [Muscle]
    }

    var exercises: [String: Exercise]
    var classes: [String: GymClass]

    init(exercises: [String: Exercise] = [:], classes: [String: GymClass] = [:]) {
        self.exercises = exercises
        self.classes = classes
    }
}

/// Hard sets per muscle group (SPEC §19.2): an exercise's primary groups count every set; its secondary
/// groups count `secondaryWeight` of a set (½ for the weekly minimum, 0 for the maximum and for hard days,
/// so pressing doesn't make every day a shoulder day); a class counts by intensity for each group it loads.
enum WeeklyVolume {
    static func load(of day: PlanDraft.Day, catalog: TrainingCatalog,
                     secondaryWeight: Double = 0.5) -> [MuscleGroup: Double] {
        var load: [MuscleGroup: Double] = [:]
        switch day.kind {
        case .gym:
            for item in day.items {
                guard let ex = catalog.exercises[item.exerciseId], item.sets > 0 else { continue }
                let primary = Set(ex.primary.map(\.group))
                let secondary = Set(ex.secondary.map(\.group)).subtracting(primary)
                for group in primary { load[group, default: 0] += Double(item.sets) }
                guard secondaryWeight > 0 else { continue }
                for group in secondary { load[group, default: 0] += Double(item.sets) * secondaryWeight }
            }
        case .class:
            if let c = day.classId.flatMap({ catalog.classes[$0] }), c.intensity.setsPerMuscle > 0 {
                for group in Set(c.muscles.map(\.group)) { load[group, default: 0] += Double(c.intensity.setsPerMuscle) }
            }
        case .cardio, .rest:
            break
        }
        return load
    }

    static func weekly(_ plan: PlanDraft, catalog: TrainingCatalog,
                       secondaryWeight: Double = 0.5) -> [MuscleGroup: Double] {
        plan.days.reduce(into: [:]) { total, day in
            for (group, sets) in load(of: day, catalog: catalog, secondaryWeight: secondaryWeight) {
                total[group, default: 0] += sets
            }
        }
    }

    /// Groups a day trains hard: at least 4 sets where it is a primary muscle, or a hard class that loads them.
    static func hardGroups(of day: PlanDraft.Day, catalog: TrainingCatalog) -> Set<MuscleGroup> {
        if day.kind == .class, let c = day.classId.flatMap({ catalog.classes[$0] }) {
            return c.intensity == .hard ? Set(c.muscles.map(\.group)) : []
        }
        return Set(load(of: day, catalog: catalog, secondaryWeight: 0).filter { $0.value >= 4 }.keys)
    }

    /// Estimated minutes for a gym day: every set takes 40 s of work plus its rest.
    static func minutes(of day: PlanDraft.Day) -> Int {
        let seconds = day.items.reduce(0) { $0 + max($1.sets, 0) * (40 + max($1.restSeconds, 0)) }
        return Int((Double(seconds) / 60).rounded(.up))
    }
}
