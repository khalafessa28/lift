import Foundation

/// Muscles as named by free-exercise-db (SPEC §2).
enum Muscle: String, Codable, Sendable, CaseIterable {
    case abdominals, abductors, adductors, biceps, calves, chest, forearms, glutes, hamstrings, lats
    case lowerBack = "lower back"
    case middleBack = "middle back"
    case neck, quadriceps, shoulders, traps, triceps

    /// The group used for weekly volume and recovery (SPEC §19.2).
    var group: MuscleGroup {
        switch self {
        case .chest: .chest
        case .lats, .middleBack, .traps: .back
        case .lowerBack: .lowerBack
        case .shoulders, .neck: .shoulders
        case .quadriceps, .adductors: .quads
        case .hamstrings: .hamstrings
        case .glutes, .abductors: .glutes
        case .calves: .calves
        case .biceps, .triceps, .forearms: .arms
        case .abdominals: .core
        }
    }
}

/// Muscle groups the coach counts. The first six are the "major" groups of SPEC §19.2.
enum MuscleGroup: String, Codable, Sendable, CaseIterable {
    case chest, back, shoulders, quads, hamstrings, glutes
    case lowerBack, arms, core, calves

    static let major: [MuscleGroup] = [.chest, .back, .shoulders, .quads, .hamstrings, .glutes]

    var isMajor: Bool { Self.major.contains(self) }
}

/// Equipment as named by free-exercise-db; anything unknown reads as `.other`.
enum Equipment: String, Codable, Sendable, CaseIterable {
    case barbell, dumbbell, cable, machine, kettlebells, bands
    case bodyOnly = "body only"
    case ezBar = "e-z curl bar"
    case other

    init(from decoder: any Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = Equipment(rawValue: raw) ?? .other
    }
}

/// How hard a group class is (SPEC §19.2): hard 4, moderate 2, light 0 sets per loaded muscle.
enum ClassIntensity: String, Codable, Sendable, CaseIterable {
    case light, moderate, hard

    var setsPerMuscle: Int {
        switch self {
        case .light: 0
        case .moderate: 2
        case .hard: 4
        }
    }
}
