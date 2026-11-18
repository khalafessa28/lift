import Foundation

/// A bundled, read-only exercise with the app's own Arabic/English text (SPEC §2, §19).
struct LibraryExercise: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var nameEn: String
    var nameAr: String
    var equipment: Equipment
    var mechanic: String
    var level: String
    var primaryMuscles: [Muscle]
    var secondaryMuscles: [Muscle]
    var howToEn: [String]
    var howToAr: [String]
    var cuesEn: [String]
    var cuesAr: [String]
    var goalEn: String
    var goalAr: String
    /// Bundled image file names (`ex-<id>-0.jpg`).
    var images: [String]

    var isCompound: Bool { mechanic == "compound" }

    /// Groups the exercise trains hard (its primary muscles).
    var primaryGroups: Set<MuscleGroup> { Set(primaryMuscles.map(\.group)) }

    func name(arabic: Bool) -> String { arabic ? nameAr : nameEn }
}

/// A group class type from the catalogue (SPEC §19.2).
struct GymClass: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var nameEn: String
    var nameAr: String
    var intensity: ClassIntensity
    var muscles: [Muscle]
    var descriptionEn: String
    var descriptionAr: String

    func name(arabic: Bool) -> String { arabic ? nameAr : nameEn }
}

/// The bundled exercise and class catalogue with Arabic/English search.
struct ExerciseLibrary: Sendable {
    let exercises: [LibraryExercise]
    let classes: [GymClass]
    private let byId: [String: LibraryExercise]
    private let classById: [String: GymClass]
    private let searchKeys: [String: String]

    init(exercises: [LibraryExercise], classes: [GymClass] = []) {
        self.exercises = exercises
        self.classes = classes
        self.byId = Dictionary(exercises.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        self.classById = Dictionary(classes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        self.searchKeys = Dictionary(
            exercises.map { ex in
                let id = ex.id.replacingOccurrences(of: "_", with: " ")
                return (ex.id, SearchText.normalize("\(ex.nameEn) \(ex.nameAr) \(id)"))
            },
            uniquingKeysWith: { first, _ in first })
    }

    static let empty = ExerciseLibrary(exercises: [])

    private struct ExerciseFile: Decodable {
        var version: Int
        var exercises: [LibraryExercise]
    }

    private struct ClassFile: Decodable {
        var version: Int
        var classes: [GymClass]
    }

    static func load(exercises: Data, classes: Data?) throws -> ExerciseLibrary {
        let decoder = JSONDecoder()
        let list = try decoder.decode(ExerciseFile.self, from: exercises).exercises
        let classList = try classes.map { try decoder.decode(ClassFile.self, from: $0).classes } ?? []
        return ExerciseLibrary(exercises: list, classes: classList)
    }

    static func loadBundled(bundle: Bundle = .main) throws -> ExerciseLibrary {
        guard let url = bundle.url(forResource: "exercises", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let classes = bundle.url(forResource: "classes", withExtension: "json").flatMap { try? Data(contentsOf: $0) }
        return try load(exercises: Data(contentsOf: url), classes: classes)
    }

    func exercise(id: String) -> LibraryExercise? { byId[id] }

    /// What the training rules need (Engine/Training never reads the library itself).
    var catalog: TrainingCatalog {
        TrainingCatalog(
            exercises: byId.mapValues { .init(primary: $0.primaryMuscles, secondary: $0.secondaryMuscles,
                                              isCompound: $0.isCompound, isBodyweight: $0.equipment == .bodyOnly) },
            classes: classById.mapValues { .init(intensity: $0.intensity, muscles: $0.muscles) })
    }

    func gymClass(id: String?) -> GymClass? { id.flatMap { classById[$0] } }

    /// URL of a bundled image.
    static func imageURL(_ name: String, bundle: Bundle = .main) -> URL? {
        let base = (name as NSString).deletingPathExtension
        return bundle.url(forResource: base, withExtension: "jpg")
    }

    /// Every word of the query must appear; names that start with the query rank first.
    /// `muscle` and `equipment` narrow the result; an empty query lists everything that passes them.
    func search(_ query: String = "", muscle: MuscleGroup? = nil, equipment: Equipment? = nil,
                limit: Int = 200) -> [LibraryExercise] {
        let q = SearchText.normalize(query)
        let words = q.split(separator: " ").map(String.init)
        var scored: [(LibraryExercise, Int)] = []
        for ex in exercises {
            if let muscle, !ex.primaryGroups.contains(muscle) { continue }
            if let equipment, ex.equipment != equipment { continue }
            guard let key = searchKeys[ex.id] else { continue }
            if !words.allSatisfy({ key.contains($0) }) { continue }
            let starts = !q.isEmpty && (SearchText.normalize(ex.nameEn).hasPrefix(q)
                                        || SearchText.normalize(ex.nameAr).hasPrefix(q))
            scored.append((ex, starts ? 0 : 1))
        }
        return scored.sorted { ($0.1, $0.0.nameEn) < ($1.1, $1.0.nameEn) }.prefix(limit).map(\.0)
    }

    /// Exercises that train the same primary muscle groups — for swapping one in the plan when the
    /// equipment is taken or the exercise is too hard. Ranked: same main muscles first, then other
    /// equipment (a busy machine is the usual reason), then easier levels, then name.
    /// `excluding` drops exercises already in the same session.
    func alternatives(to id: String, excluding: Set<String> = [], equipment: Equipment? = nil,
                      limit: Int = 8) -> [LibraryExercise] {
        guard let ex = byId[id] else { return [] }
        let groups = ex.primaryGroups
        func rank(_ e: LibraryExercise) -> (Int, Int, Int, String) {
            (e.primaryGroups == groups ? 0 : 1, e.equipment == ex.equipment ? 1 : 0, Self.levelRank(e.level), e.nameEn)
        }
        return exercises
            .filter { $0.id != id && !excluding.contains($0.id) && !$0.primaryGroups.isDisjoint(with: groups) }
            .filter { equipment == nil || $0.equipment == equipment }
            .sorted { rank($0) < rank($1) }
            .prefix(limit).map { $0 }
    }

    /// beginner 0, intermediate 1, expert 2; unknown levels sort last.
    static func levelRank(_ level: String) -> Int {
        switch level {
        case "beginner": 0
        case "intermediate": 1
        case "expert": 2
        default: 3
        }
    }
}
