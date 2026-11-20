import SwiftUI

/// The active plan: why this split, each day, weekly sets per muscle and what the checker noticed.
struct PlanView: View {
    @Environment(AppModel.self) private var model
    @State private var showSetup = false

    var body: some View {
        let _ = model.revision
        let library = model.exercises
        if let plan = model.training.activePlan() {
            let draft = model.training.draft(of: plan)
            let issues = PlanValidator.validate(draft, limits: model.trainingLimits, catalog: library.catalog)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    GlassCard {
                        Text(TrainingText.name(of: plan)).font(.title3.weight(.semibold))
                        let rationale = TrainingText.rationale(of: plan)
                        if !rationale.isEmpty {
                            Text(rationale).font(.callout).foregroundStyle(.secondary)
                        }
                    }

                    SectionTitle(title: "The week")
                    ForEach(TrainingText.orderedWeekdays, id: \.self) { weekday in
                        let days = plan.sortedDays.filter { $0.weekday == weekday && $0.kind != .rest }
                        VStack(alignment: .leading, spacing: 8) {
                            Text(TrainingText.weekdayName(weekday)).font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            if days.isEmpty {
                                Label("Rest", systemImage: "moon.zzz").foregroundStyle(.secondary)
                            }
                            ForEach(days) { day in
                                NavigationLink(value: CoachRoute.planDay(day.dayId)) { PlanDaySummary(day: day) }
                                    .buttonStyle(.plain)
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .glassEffect(.regular, in: .rect(cornerRadius: 20))
                    }

                    VolumeCard(draft: draft)

                    if !issues.isEmpty {
                        GlassCard {
                            Label("Worth a look", systemImage: "exclamationmark.triangle").font(.headline)
                                .foregroundStyle(Theme.amber)
                            ForEach(issues, id: \.self) { issue in
                                Text("• " + issue.text).font(.callout)
                            }
                        }
                    }

                    Button { showSetup = true } label: {
                        Label("Build a new plan", systemImage: "arrow.triangle.2.circlepath")
                            .frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.glass)
                }
                .padding(16)
            }
            .background(AssistantBackground())
            .navigationTitle(Text("My plan"))
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showSetup) { TrainingSetupView() }
        } else {
            ContentUnavailableView("No plan yet", systemImage: "calendar")
        }
    }
}

/// Weekly hard sets per major muscle against the 10–20 range (SPEC §19.2).
struct VolumeCard: View {
    @Environment(AppModel.self) private var model
    var draft: PlanDraft

    var body: some View {
        let volume = WeeklyVolume.weekly(draft, catalog: model.exercises.catalog)
        let minimum = PlanValidator.minWeeklySets(model.training.profile().experience)
        if draft.days.contains(where: { $0.kind == .gym }) {
            GlassCard {
                Label("Sets per week", systemImage: "chart.bar").font(.headline)
                Text("Muscles grow best with about \(minimum.text)–\(PlanValidator.maxWeeklySets.text) hard sets a week.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(MuscleGroup.major, id: \.self) { group in
                    VolumeBar(title: group.title, sets: volume[group] ?? 0, minimum: Double(minimum),
                              maximum: Double(PlanValidator.maxWeeklySets))
                }
            }
        }
    }
}

/// Sets a week on a 0–24 scale with the recommended range shaded; amber outside the range.
struct VolumeBar: View {
    var title: LocalizedStringResource
    var sets: Double
    var minimum: Double
    var maximum: Double
    private let scale = 24.0

    var body: some View {
        let inRange = sets >= minimum && sets <= maximum
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.subheadline)
                Spacer()
                Text("\(sets.decimals(1)) sets").font(.subheadline.monospacedDigit())
                    .foregroundStyle(inRange ? Color.secondary : Theme.amber)
            }
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.08))
                    Rectangle().fill(Theme.mint.opacity(0.18))
                        .frame(width: w * (maximum - minimum) / scale)
                        .offset(x: w * minimum / scale)
                    Capsule().fill(inRange ? Theme.mint : Theme.amber)
                        .frame(width: max(8, w * min(1, sets / scale)))
                }
                .clipShape(Capsule())
            }
            .frame(height: 8)
        }
        .accessibilityElement(children: .combine)
    }
}

/// One plan day: its exercises with sets, reps and rest, or the class it holds. Gym days can be
/// edited here: add, remove, reorder, change sets and reps, swap; any day can move to another weekday.
struct PlanDayView: View {
    @Environment(AppModel.self) private var model
    var dayId: String
    @State private var swapping: PlanExercise?
    @State private var editing: PlanExercise?
    @State private var adding = false
    @State private var openWorkout: Workout?

    var body: some View {
        let _ = model.revision
        let library = model.exercises
        if let plan = model.training.activePlan(), let day = plan.sortedDays.first(where: { $0.dayId == dayId }) {
            List {
                Section {
                    PlanDaySummary(day: day).listRowBackground(Color.clear)
                }
                switch day.kind {
                case .gym:
                    Section {
                        let items = day.sortedItems
                        let labels = SetFlow.supersetLabels(items.map(\.supersetGroup))
                        ForEach(Array(items.enumerated()), id: \.element.persistentModelID) { index, item in
                            let isLast = index == items.count - 1
                            NavigationLink(value: CoachRoute.planExercise(dayId: day.dayId, order: item.order)) {
                                PlanExerciseRow(item: item, superset: labels[index])
                            }
                            .swipeActions(edge: .leading) {
                                if item.supersetGroup != nil || !isLast {
                                    Button { model.toggleSuperset(item) } label: {
                                        if item.supersetGroup != nil {
                                            Label("Out of superset", systemImage: "link.badge.minus")
                                        } else {
                                            Label("Superset with next", systemImage: "link")
                                        }
                                    }
                                    .tint(Theme.magenta)
                                }
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) { model.removeExercise(item) } label: {
                                    Label("Remove", systemImage: "trash")
                                }
                                Button { swapping = item } label: {
                                    Label("Swap", systemImage: "arrow.triangle.swap")
                                }
                                .tint(Theme.sky)
                                Button { editing = item } label: {
                                    Label("Sets and reps", systemImage: "slider.horizontal.3")
                                }
                                .tint(Theme.frost)
                            }
                            .contextMenu {
                                Button { editing = item } label: {
                                    Label("Sets and reps", systemImage: "slider.horizontal.3")
                                }
                                if item.supersetGroup != nil {
                                    Button { model.toggleSuperset(item) } label: {
                                        Label("Out of superset", systemImage: "link.badge.minus")
                                    }
                                } else if !isLast {
                                    Button { model.toggleSuperset(item) } label: {
                                        Label("Superset with next", systemImage: "link")
                                    }
                                }
                                Button { swapping = item } label: {
                                    Label("Swap exercise", systemImage: "arrow.triangle.swap")
                                }
                                Button(role: .destructive) { model.removeExercise(item) } label: {
                                    Label("Remove", systemImage: "trash")
                                }
                            }
                        }
                        .onDelete { offsets in
                            let items = day.sortedItems
                            for index in offsets where index < items.count { model.removeExercise(items[index]) }
                        }
                        .onMove { model.moveExercises(in: day, from: $0, to: $1) }

                        Button { adding = true } label: {
                            Label("Add exercise", systemImage: "plus.circle")
                        }
                        if !day.sortedItems.isEmpty {
                            Button {
                                if let active = model.workouts.active(), active.planDayId == day.dayId {
                                    openWorkout = active
                                } else {
                                    openWorkout = model.startWorkout(from: day, title: TrainingText.title(of: day, library: library))
                                }
                            } label: {
                                Label("Start this workout now", systemImage: "play.fill")
                            }
                        }
                    } header: {
                        Text("Exercises")
                    } footer: {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Reps: stop when one or two more would be possible with good form. When every set reaches the top of the range, add a little weight.")
                            Text("Swipe an exercise or press and hold it to change its sets and reps, swap it, remove it or pair it with the next as a superset. Tap Edit to reorder.")
                        }
                    }
                case .class:
                    if let c = library.gymClass(id: day.classId) {
                        Section {
                            NavigationLink(value: CoachRoute.gymClass(c.id)) { ClassRow(item: c) }
                        }
                    }
                case .cardio, .rest:
                    EmptyView()
                }
            }
            .scrollContentBackground(.hidden)
            .background(AssistantBackground())
            .navigationTitle(Text("\(TrainingText.weekdayName(day.weekday))"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) { moveMenu(day, plan: plan) }
                if day.kind == .gym, !day.sortedItems.isEmpty {
                    ToolbarItem(placement: .primaryAction) { EditButton() }
                }
            }
            .sheet(item: $swapping) { SwapExerciseSheet(item: $0) }
            .sheet(item: $editing) { PrescriptionSheet(item: $0) }
            .sheet(isPresented: $adding) { AddExerciseSheet(day: day) }
            .fullScreenCover(item: $openWorkout) { WorkoutView(workout: $0) }
        } else {
            ContentUnavailableView("Day not found", systemImage: "calendar")
        }
    }

    /// Moves the day to another weekday; a weekday that already has training swaps with this one.
    private func moveMenu(_ day: PlanDay, plan: TrainingPlan) -> some View {
        Menu {
            Section {
                ForEach(TrainingText.orderedWeekdays.filter { $0 != day.weekday }, id: \.self) { weekday in
                    let there = plan.sortedDays.filter { $0.weekday == weekday && $0.kind != .rest }
                    Button { model.moveDay(day, to: weekday) } label: {
                        if there.isEmpty {
                            Text(TrainingText.weekdayName(weekday))
                        } else {
                            Text(TrainingText.weekdayName(weekday))
                            Text("Swaps with \(there.map { TrainingText.title(of: $0, library: model.exercises) }.formatted(.list(type: .and).locale(L10n.locale)))")
                        }
                    }
                }
            } header: {
                Text("Move to")
            }
        } label: {
            Label("Move day", systemImage: "calendar.badge.clock")
        }
    }
}

/// An exercise opened from a plan day: the detail page plus swapping in place. Follows the slot,
/// so after a swap it shows the new exercise.
struct PlanExerciseDetailView: View {
    @Environment(AppModel.self) private var model
    var dayId: String
    var order: Int

    var body: some View {
        let _ = model.revision
        if let item = model.training.activePlan()?.sortedDays.first(where: { $0.dayId == dayId })?
            .sortedItems.first(where: { $0.order == order }) {
            ExerciseDetailView(exerciseId: item.exerciseId, planItem: item)
        } else {
            ContentUnavailableView("Exercise not found", systemImage: "questionmark.circle")
        }
    }
}

struct PlanExerciseRow: View {
    @Environment(AppModel.self) private var model
    var item: PlanExercise
    /// Superset letter, when the exercise is paired.
    var superset: String? = nil

    var body: some View {
        let exercise = model.exercises.exercise(id: item.exerciseId)
        HStack(spacing: 12) {
            ExerciseImage(name: exercise?.images.first)
                .frame(width: 56, height: 40)
                .clipShape(.rect(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 3) {
                Text(TrainingText.exerciseName(item.exerciseId, library: model.exercises))
                Text("\(TrainingText.prescription(sets: item.sets, repsMin: item.repsMin, reps: item.reps)) · rest \(item.restSeconds.text) s")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                if let superset {
                    SupersetTag(letter: superset)
                }
            }
        }
    }
}

/// "Superset A" tag.
struct SupersetTag: View {
    var letter: String

    var body: some View {
        Label { Text("Superset \(letter)") } icon: { Image(systemName: "link") }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(Theme.magenta)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(Theme.magenta.opacity(0.15), in: .capsule)
    }
}
