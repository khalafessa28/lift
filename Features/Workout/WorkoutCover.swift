import SwiftUI

extension View {
    /// Shows the live workout full screen while `workout` is set. Presented through `isPresented`
    /// rather than `item:` so it doesn't lean on the `@Model` macro's `Identifiable` conformance,
    /// which Xcode's incremental type check sometimes can't see yet.
    func workoutCover(_ workout: Binding<Workout?>) -> some View {
        fullScreenCover(isPresented: Binding(get: { workout.wrappedValue != nil },
                                             set: { if !$0 { workout.wrappedValue = nil } })) {
            if let current = workout.wrappedValue { WorkoutView(workout: current) }
        }
    }
}
