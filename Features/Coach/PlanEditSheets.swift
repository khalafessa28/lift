import SwiftUI

/// Sets, rep range and rest for one exercise in the plan.
struct PrescriptionSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var item: PlanExercise
    @State private var sets = 3
    @State private var repsMin = 8
    @State private var reps = 12
    @State private var rest = 90

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let exercise = model.exercises.exercise(id: item.exerciseId) {
                        ExerciseRow(exercise: exercise)
                    } else {
                        Text(TrainingText.exerciseName(item.exerciseId, library: model.exercises))
                    }
                }
                Section {
                    Stepper(value: $sets, in: TrainingRepository.setsRange) {
                        LabeledContent("Sets", value: sets.text)
                    }
                    Stepper(value: $repsMin, in: TrainingRepository.repsRange) {
                        LabeledContent("Fewest reps", value: repsMin.text)
                    }
                    .onChange(of: repsMin) { _, new in if reps < new { reps = new } }
                    Stepper(value: $reps, in: TrainingRepository.repsRange) {
                        LabeledContent("Most reps", value: reps.text)
                    }
                    .onChange(of: reps) { _, new in if repsMin > new { repsMin = new } }
                    Stepper(value: $rest, in: TrainingRepository.restRange, step: 15) {
                        LabeledContent("Rest", value: String(localized: "\(rest.text) s"))
                    }
                } footer: {
                    Text("For building muscle most sets land between 6 and 15 reps. Rest about 2 minutes after big lifts and about 1 minute after small ones.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(AssistantBackground())
            .navigationTitle(Text("Sets and reps"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        model.updatePrescription(item, sets: sets, repsMin: repsMin, reps: reps, restSeconds: rest)
                        dismiss()
                    }
                }
            }
            .onAppear {
                sets = item.sets
                repsMin = item.repsMin
                reps = item.reps
                rest = item.restSeconds
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Picks an exercise to add to a gym day. Sets, reps and rest start from the owner's experience.
struct AddExerciseSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var day: PlanDay
    @State private var query = ""
    @State private var muscle: MuscleGroup?

    var body: some View {
        let inDay = Set(day.sortedItems.map(\.exerciseId))
        let results = model.exercises.search(query, muscle: muscle).filter { !inDay.contains($0.id) }
        NavigationStack {
            List {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        FilterChip(title: "All muscles", selected: muscle == nil) { muscle = nil }
                        ForEach(MuscleGroup.allCases, id: \.self) { group in
                            FilterChip(title: group.title, selected: muscle == group) {
                                muscle = muscle == group ? nil : group
                            }
                        }
                    }
                    .padding(.horizontal, 4)
                }
                .scrollIndicators(.hidden)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))

                Section {
                    if results.isEmpty {
                        Text("No exercise matches.").foregroundStyle(.secondary)
                    }
                    ForEach(results) { exercise in
                        Button {
                            model.addExercise(exercise.id, to: day)
                            dismiss()
                        } label: {
                            ExerciseRow(exercise: exercise).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(Text("Adds the exercise to this day"))
                    }
                } footer: {
                    Text("Sets, reps and rest start from your experience; change them after adding.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(AssistantBackground())
            .searchable(text: $query, prompt: Text("Search exercises"))
            .navigationTitle(Text("Add exercise"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }
}
