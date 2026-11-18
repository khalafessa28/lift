import Foundation
import SwiftData

/// Builds the SwiftData container. CloudKit stays off until the schema is stable (SPEC §4, phase 3 #5).
enum Persistence {
    static var models: [any PersistentModel.Type] {
        [UserProfile.self, FoodItem.self, FoodLogEntry.self, MealTemplate.self, MealTemplateItem.self,
         BodyWeight.self, BodyMeasurement.self, DayCompletion.self,
         TrainingProfile.self, TrainingPlan.self, PlanDay.self, PlanExercise.self, SessionCheckIn.self,
         Workout.self, WorkoutEntry.self, WorkoutSet.self]
    }

    static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema(models)
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory,
                                               cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: [configuration])
    }
}
