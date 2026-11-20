import SwiftUI

/// The plan intake form (SPEC §19.1): goal, where, how many days and which, experience, session length and
/// limits. Its answers go into the training profile; then the suitable plans for them are shown to pick from.
/// The coach chat starts here too, so it never builds a plan on assumed values.
struct TrainingSetupView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var goal: TrainingGoal = .recomposition
    @State private var modality: TrainingModality = .gym
    @State private var days = 3
    @State private var weekdays: Set<Int> = []
    @State private var experience: TrainingExperience = .new
    @State private var minutes = 60
    @State private var limitations = ""
    @State private var loaded = false
    @State private var showOptions = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Your goal") {
                    Picker("Goal", selection: $goal) {
                        ForEach(TrainingGoal.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }

                Section("Where do you train?") {
                    Picker("Place", selection: $modality) {
                        ForEach(TrainingModality.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }

                Section {
                    Stepper(value: $days, in: 1...6) {
                        LabeledContent("Days a week", value: days.text)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Which days suit you?").font(.subheadline)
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
                        Text(weekdayHint).font(.caption).foregroundStyle(weekdays.count == days ? Theme.mint : .secondary)
                    }
                } header: {
                    Text("When")
                }

                Section("Level and time") {
                    Picker("Experience", selection: $experience) {
                        ForEach(TrainingExperience.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Stepper(value: $minutes, in: 30...120, step: 15) {
                        LabeledContent("Session length", value: String(localized: "\(minutes.text) min"))
                    }
                    TextField("Injuries or limits (optional)", text: $limitations, axis: .vertical)
                }

                Section {
                    Button {
                        saveIntake()
                        showOptions = true
                    } label: {
                        Text("Show suitable plans").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(GradientButtonStyle())
                    .listRowBackground(Color.clear)
                } footer: {
                    Text("Your answers are saved for the coach, so it never assumes them.")
                }
            }
            .navigationTitle(Text("Plan form"))
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $showOptions) {
                PlanOptionsView(options: options, onUse: use)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .onAppear(perform: load)
        }
    }

    private var weekdayHint: String {
        switch weekdays.count {
        case 0: String(localized: "Optional: without a choice, the days are spread over the week.")
        case days: String(localized: "Your days are set.")
        case ..<days: String(localized: "Picked \(weekdays.count.text) of \(days.text): the rest are spread out.")
        default: String(localized: "Picked \(weekdays.count.text) for \(days.text) days: the best spread among them is used.")
        }
    }

    private var profile: StarterPlans.Profile {
        .init(daysPerWeek: days, preferredWeekdays: Array(weekdays), modality: modality, experience: experience,
              sessionMinutes: minutes, goal: goal)
    }

    private var options: [StarterPlan] {
        StarterPlans.options(for: profile, catalog: model.exercises.catalog)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        let p = model.training.profile()
        goal = p.goal ?? TrainingGoal(model.profile.goal)
        guard p.intakeDone else { return }  // defaults are not answers: start from the form's own defaults
        days = min(p.daysPerWeek, 6)
        weekdays = Set(p.preferredWeekdays)
        modality = p.modality
        experience = p.experience
        minutes = p.sessionMinutes
        limitations = p.limitations
    }

    private func saveIntake() {
        model.saveTrainingIntake(goal: goal, modality: modality, days: days, weekdays: Array(weekdays),
                                 experience: experience, minutes: minutes,
                                 limitations: limitations.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private func use(_ starter: StarterPlan) {
        saveIntake()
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

/// The plans that suit the intake answers, recommended first; each opens its full preview.
struct PlanOptionsView: View {
    @Environment(AppModel.self) private var model
    var options: [StarterPlan]
    var onUse: (StarterPlan) -> Void

    var body: some View {
        let library = model.exercises
        List {
            Section {
                ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                    NavigationLink {
                        PlanPreviewView(starter: option, onUse: onUse)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(option.rationale.name).font(.headline)
                                if index == 0 {
                                    Pill(text: String(localized: "Recommended"), symbol: "star.fill")
                                }
                            }
                            Text(option.rationale.text).font(.callout).foregroundStyle(.secondary)
                            ForEach(Array(option.draft.days.enumerated()), id: \.offset) { dayIndex, day in
                                Text("\(TrainingText.weekdayName(day.weekday)) — \(option.labels[dayIndex]?.title ?? TrainingText.title(of: day, library: library))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            } footer: {
                Text("Every plan is checked: enough weekly sets per muscle, no muscle trained hard two days in a row, sessions within your time. Any day can be changed later, or with the coach.")
            }
        }
        .navigationTitle(Text("Suitable plans"))
        .navigationBarTitleDisplayMode(.inline)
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
