import SwiftUI

/// Picks a replacement for one exercise in the plan: same muscles first, other equipment next
/// (the machine is busy), easier ones before harder. Sets, reps and rest stay as they were.
struct SwapExerciseSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    /// The plan slot to swap, or…
    var item: PlanExercise?
    /// …an exercise in a workout (the plan stays as it is).
    var entry: WorkoutEntry?
    @State private var equipment: Equipment?

    init(item: PlanExercise) { self.item = item }
    init(entry: WorkoutEntry) { self.entry = entry }

    private var currentId: String { item?.exerciseId ?? entry?.exerciseId ?? "" }

    private var inSession: Set<String> {
        if let item { return Set(item.day?.sortedItems.map(\.exerciseId) ?? []) }
        return Set(entry?.workout?.sortedEntries.map(\.exerciseId) ?? [])
    }

    private func pick(_ id: String) {
        if let item { model.swapExercise(item, to: id) }
        if let entry {
            model.workouts.swap(entry, to: id, catalog: model.exercises.catalog)
            model.workoutDidChange()
        }
        dismiss()
    }

    var body: some View {
        let library = model.exercises
        let all = library.alternatives(to: currentId, excluding: inSession, limit: 40)
        let gear = Equipment.allCases.filter { kind in all.contains { $0.equipment == kind } }
        let shown = equipment.map { kind in all.filter { $0.equipment == kind } } ?? all
        NavigationStack {
            List {
                Section {
                    if let current = library.exercise(id: currentId) {
                        ExerciseRow(exercise: current)
                    }
                } header: {
                    if item != nil { Text("Now in the plan") } else { Text("Now in this workout") }
                } footer: {
                    if item != nil {
                        Text("Sets, reps and rest stay the same.")
                    } else {
                        Text("Only this workout changes; the plan stays the same.")
                    }
                }

                if gear.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            FilterChip(title: "All", selected: equipment == nil) { equipment = nil }
                            ForEach(gear, id: \.self) { kind in
                                FilterChip(title: kind.title, selected: equipment == kind) {
                                    equipment = equipment == kind ? nil : kind
                                }
                            }
                        }
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                }

                Section {
                    ForEach(shown) { alt in
                        Button { pick(alt.id) } label: {
                            ExerciseRow(exercise: alt).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(Text("Replaces the exercise in the plan"))
                    }
                } header: {
                    Text("Works the same muscles")
                }
            }
            .scrollContentBackground(.hidden)
            .background(AssistantBackground())
            .navigationTitle(Text("Swap exercise"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .overlay {
                if all.isEmpty {
                    ContentUnavailableView("No alternatives", systemImage: "arrow.triangle.swap")
                }
            }
        }
    }
}
