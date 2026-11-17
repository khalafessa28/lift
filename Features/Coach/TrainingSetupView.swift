import SwiftUI

/// Builds a plan offline from a few answers (SPEC §19.2 templates): days, weekdays, gym or classes,
/// experience and session length. The coach chat (online) comes on top of this.
struct TrainingSetupView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var days = 3
    @State private var weekdays: Set<Int> = []
    @State private var modality: TrainingModality = .gym
    @State private var experience: TrainingExperience = .new
    @State private var minutes = 60
    @State private var limitations = ""
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper(value: $days, in: 1...7) {
                        LabeledContent("Days a week", value: days.text)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Preferred days (optional)").font(.subheadline)
                        HStack(spacing: 4) {
                            ForEach(TrainingText.orderedWeekdays, id: \.self) { weekday in
                                let on = weekdays.contains(weekday)
                                Button {
                                    if on { weekdays.remove(weekday) } else { weekdays.insert(weekday) }
                                } label: {
                                    Text(TrainingText.weekdayName(weekday, short: true))
                                        .font(.caption.weight(on ? .bold : .regular))
                                        .frame(maxWidth: .infinity, minHeight: 34)
                                        .foregroundStyle(on ? Color.white : Color.primary)
                                        .background(on ? AnyShapeStyle(Theme.buttonGradient) : AnyShapeStyle(.white.opacity(0.08)),
                                                    in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(Text(TrainingText.weekdayName(weekday)))
                                .accessibilityAddTraits(on ? .isSelected : [])
                            }
                        }
                    }
                } header: {
                    Text("When")
                }

                Section("How") {
                    Picker("Training", selection: $modality) {
                        ForEach(TrainingModality.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Picker("Experience", selection: $experience) {
                        ForEach(TrainingExperience.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Stepper(value: $minutes, in: 30...120, step: 15) {
                        LabeledContent("Session length", value: String(localized: "\(minutes.text) min"))
                    }
                    TextField("Injuries or limits (optional)", text: $limitations, axis: .vertical)
                }

                Section {
                    NavigationLink {
                        PlanPreviewView(starter: starter, onUse: use)
                    } label: {
                        Text("Show my plan").font(.headline)
                    }
                } footer: {
                    Text("The plan follows your goal: building muscle while losing fat. You can change any day later.")
                }
            }
            .navigationTitle(Text("Build my plan"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .onAppear(perform: load)
        }
    }

    private var starter: StarterPlan {
        StarterPlans.plan(for: .init(daysPerWeek: days, preferredWeekdays: Array(weekdays), modality: modality,
                                     experience: experience, sessionMinutes: minutes),
                          catalog: model.exercises.catalog)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        let p = model.training.profile()
        days = p.daysPerWeek
        weekdays = Set(p.preferredWeekdays)
        modality = p.modality
        experience = p.experience
        minutes = p.sessionMinutes
        limitations = p.limitations
    }

    private func use(_ starter: StarterPlan) {
        let p = model.training.profile()
        p.daysPerWeek = days
        p.preferredWeekdays = Array(weekdays)
        p.modality = modality
        p.experience = experience
        p.sessionMinutes = minutes
        p.limitations = limitations
        var draft = starter.draft
        // Keys, not text: the names follow the phone's language (TrainingText).
        draft.name = starter.rationale.token
        for index in draft.days.indices {
            if let label = starter.labels[index] { draft.days[index].title = label.rawValue }
        }
        model.usePlan(draft)
        dismiss()
    }
}

/// The proposed plan before it is used: days, exercises, weekly sets and the checker's notes.
struct PlanPreviewView: View {
    @Environment(AppModel.self) private var model
    var starter: StarterPlan
    var onUse: (StarterPlan) -> Void

    var body: some View {
        let library = model.exercises
        let draft = starter.draft
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(starter.rationale.name).font(.headline)
                    Text(starter.rationale.text).font(.callout).foregroundStyle(.secondary)
                }
            }
            ForEach(Array(draft.days.enumerated()), id: \.offset) { index, day in
                Section {
                    switch day.kind {
                    case .gym:
                        ForEach(Array(day.items.enumerated()), id: \.offset) { _, item in
                            NavigationLink {
                                ExerciseDetailView(exerciseId: item.exerciseId)
                            } label: {
                                LabeledContent(TrainingText.exerciseName(item.exerciseId, library: library),
                                               value: TrainingText.prescription(sets: item.sets, repsMin: item.repsMin,
                                                                                reps: item.reps))
                            }
                        }
                    case .class:
                        if let c = library.gymClass(id: day.classId) {
                            NavigationLink { ClassDetailView(classId: c.id) } label: { ClassRow(item: c) }
                        }
                    case .cardio, .rest:
                        EmptyView()
                    }
                } header: {
                    Text("\(TrainingText.weekdayName(day.weekday)) — \(starter.labels[index]?.title ?? TrainingText.title(of: day, library: library))")
                }
            }
            Section {
                VolumeCard(draft: draft).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            }
            Section {
                Button { onUse(starter) } label: {
                    Text("Use this plan").frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(GradientButtonStyle())
                .listRowBackground(Color.clear)
            }
        }
        .navigationTitle(Text("Your plan"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
