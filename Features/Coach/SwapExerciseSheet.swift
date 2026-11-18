import SwiftUI

/// Picks a replacement for one exercise in the plan: same muscles first, other equipment next
/// (the machine is busy), easier ones before harder. Sets, reps and rest stay as they were.
struct SwapExerciseSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var item: PlanExercise
    @State private var equipment: Equipment?

    var body: some View {
        let library = model.exercises
        let inSession = Set(item.day?.sortedItems.map(\.exerciseId) ?? [])
        let all = library.alternatives(to: item.exerciseId, excluding: inSession, limit: 40)
        let gear = Equipment.allCases.filter { kind in all.contains { $0.equipment == kind } }
        let shown = equipment.map { kind in all.filter { $0.equipment == kind } } ?? all
        NavigationStack {
            List {
                Section {
                    if let current = library.exercise(id: item.exerciseId) {
                        ExerciseRow(exercise: current)
                    }
                } header: {
                    Text("Now in the plan")
                } footer: {
                    Text("Sets, reps and rest stay the same.")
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
                        Button {
                            model.swapExercise(item, to: alt.id)
                            dismiss()
                        } label: {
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
