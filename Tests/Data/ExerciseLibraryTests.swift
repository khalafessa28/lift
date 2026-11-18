import Foundation
import Testing
@testable import Lift

@Suite("ExerciseLibrary — SPEC §2, §19")
struct ExerciseLibraryTests {
    let library = try! ExerciseLibrary.loadBundled()

    @Test func bundledExercisesLoadWithArabicTextAndImages() {
        #expect(library.exercises.count >= 40)
        #expect(Set(library.exercises.map(\.id)).count == library.exercises.count)
        for ex in library.exercises {
            #expect(!ex.nameAr.isEmpty && !ex.goalAr.isEmpty && !ex.howToAr.isEmpty, "\(ex.id)")
            #expect(ex.howToAr.count == ex.howToEn.count, "\(ex.id)")
            #expect(!ex.primaryMuscles.isEmpty, "\(ex.id)")
            #expect(ex.images.count == 2, "\(ex.id)")
            for image in ex.images {
                #expect(ExerciseLibrary.imageURL(image) != nil, "\(image)")
            }
        }
    }

    @Test func everyMajorGroupHasExercises() {
        for group in MuscleGroup.major {
            #expect(library.search(muscle: group).count >= 2, "\(group)")
        }
    }

    @Test func classesLoad() throws {
        #expect(library.classes.count >= 10)
        let spinning = try #require(library.gymClass(id: "spinning"))
        #expect(spinning.intensity == .hard)
        #expect(spinning.muscles.contains(.quadriceps))
        #expect(library.classes.allSatisfy { !$0.nameAr.isEmpty && !$0.descriptionAr.isEmpty })
    }

    @Test func searchesEnglishAndId() {
        #expect(library.search("bench").first?.id == "Barbell_Bench_Press_-_Medium_Grip")
        #expect(library.search("lat pull").map(\.id).contains("Wide-Grip_Lat_Pulldown"))
    }

    @Test func searchesArabicIgnoringVariantsAndDiacritics() {
        // "الرفعة الرومانية" typed with ه for ة and harakat.
        #expect(library.search("الرَّفعه الرومانيه").map(\.id) == ["Romanian_Deadlift"])
        #expect(library.search("سكوات").count >= 3)
    }

    @Test func filtersByMuscleAndEquipment() {
        let machinesForLegs = library.search(muscle: .quads, equipment: .machine)
        #expect(!machinesForLegs.isEmpty)
        #expect(machinesForLegs.allSatisfy { $0.equipment == .machine && $0.primaryGroups.contains(.quads) })
    }

    @Test func alternativesTrainTheSameMuscles() {
        let alts = library.alternatives(to: "Barbell_Bench_Press_-_Medium_Grip")
        #expect(!alts.isEmpty)
        #expect(alts.allSatisfy { $0.primaryGroups.contains(.chest) })
        #expect(!alts.map(\.id).contains("Barbell_Bench_Press_-_Medium_Grip"))
    }

    @Test func alternativesPutSameMusclesThenOtherEquipmentThenEasierFirst() throws {
        let id = "Barbell_Bench_Press_-_Medium_Grip"
        let original = try #require(library.exercise(id: id))
        let alts = library.alternatives(to: id, limit: 50)
        // Same main muscles before partial overlaps.
        let exact = alts.map { $0.primaryGroups == original.primaryGroups }
        #expect(exact == exact.sorted { $0 && !$1 })
        // Within the same-muscle block, other equipment comes before the same equipment.
        let block = alts.filter { $0.primaryGroups == original.primaryGroups }
        let sameGear = block.map { $0.equipment == original.equipment }
        #expect(sameGear == sameGear.sorted { !$0 && $1 })
        // Within one equipment bucket, easier levels first.
        let otherGear = block.filter { $0.equipment != original.equipment }.map { ExerciseLibrary.levelRank($0.level) }
        #expect(otherGear == otherGear.sorted())
    }

    @Test func alternativesSkipTheSessionAndFilterEquipment() throws {
        let id = "Barbell_Bench_Press_-_Medium_Grip"
        let first = try #require(library.alternatives(to: id).first)
        #expect(!library.alternatives(to: id, excluding: [first.id], limit: 50).map(\.id).contains(first.id))
        let dumbbells = library.alternatives(to: id, equipment: .dumbbell, limit: 50)
        #expect(!dumbbells.isEmpty)
        #expect(dumbbells.allSatisfy { $0.equipment == .dumbbell })
    }

    @Test func unknownEquipmentReadsAsOther() throws {
        let data = Data(#"["sled"]"#.utf8)
        #expect(try JSONDecoder().decode([Equipment].self, from: data) == [.other])
    }
}
