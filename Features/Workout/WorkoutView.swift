import SwiftUI

/// Logging a gym session set by set (SPEC §4, phase 2 #1): the general warm-up first, then each exercise
/// with its warm-up and working sets, a rest timer after every ticked set, and a summary at the end.
/// The same screen edits a finished workout (no timer, no warm-up card).
struct WorkoutView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var workout: Workout
    @State private var swapping: WorkoutEntry?
    @State private var showingExercise: String?
    @State private var confirmFinish = false
    @State private var confirmDiscard = false
    @State private var finished = false
    @State private var checkInDay: PlanDay?
    @State private var celebration: [RecordKind]?
    @FocusState private var focused: Bool

    var body: some View {
        let _ = model.revision
        NavigationStack {
            Group {
                if finished {
                    WorkoutSummary(workout: workout, rate: rateSession, close: { dismiss() })
                } else {
                    sessionList
                }
            }
            .background(AssistantBackground())
            .navigationTitle(Text(workout.title.isEmpty ? String(localized: "Workout") : workout.title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .safeAreaInset(edge: .bottom) {
                if focused {
                    // Number pads have no return key; this bar rides above the keyboard.
                    HStack {
                        Spacer()
                        Button("Done") { focused = false }
                            .fontWeight(.semibold)
                            .buttonStyle(.glass)
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 6)
                } else if !workout.isFinished {
                    RestTimerBar()
                }
            }
            .overlay(alignment: .top) {
                if let celebration {
                    RecordBanner(kinds: celebration)
                        .padding(.top, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .task(id: celebration) {
                guard celebration != nil else { return }
                try? await Task.sleep(for: .seconds(3))
                withAnimation { celebration = nil }
            }
            .sensoryFeedback(.success, trigger: celebration) { _, new in new != nil }
            .sheet(item: $swapping) { SwapExerciseSheet(entry: $0) }
            .sheet(item: $checkInDay) { CheckInSheet(day: $0) }
            .sheet(isPresented: Binding(get: { showingExercise != nil }, set: { if !$0 { showingExercise = nil } })) {
                if let id = showingExercise {
                    NavigationStack {
                        ExerciseDetailView(exerciseId: id)
                            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showingExercise = nil } } }
                    }
                }
            }
            .confirmationDialog("Some planned sets are not ticked.", isPresented: $confirmFinish, titleVisibility: .visible) {
                Button("Finish anyway") { finish() }
                Button("Keep going", role: .cancel) {}
            }
            .confirmationDialog("Discard this workout?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Discard", role: .destructive) {
                    model.deleteWorkout(workout)
                    dismiss()
                }
            } message: {
                Text("Nothing from it is kept.")
            }
            .onDisappear { model.workoutDidChange() }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if finished {
            ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
        } else if workout.isFinished {
            ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
        } else {
            ToolbarItem(placement: .cancellationAction) {
                Menu {
                    Button { dismiss() } label: { Label("Hide, keep going later", systemImage: "chevron.down") }
                    Button(role: .destructive) { confirmDiscard = true } label: {
                        Label("Discard workout", systemImage: "trash")
                    }
                } label: {
                    Label("More", systemImage: "ellipsis")
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Finish") {
                    focused = false
                    if WorkoutLog.status(model.workouts.record(of: workout)) == .done { finish() } else { confirmFinish = true }
                }
                .fontWeight(.semibold)
            }
        }
    }

    private var sessionList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if !workout.isFinished {
                    TimelineView(.periodic(from: workout.startedAt, by: 1)) { context in
                        Label(elapsed(context.date), systemImage: "stopwatch")
                            .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    WarmupCard(workout: workout, groups: groups)
                } else {
                    Text(workout.startedAt.formatted(date: .complete, time: .shortened))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                let warm = Set(Warmup.entriesNeedingWarmup(workout.sortedEntries.map(\.exerciseId),
                                                           catalog: model.exercises.catalog))
                let groups = workout.sortedEntries.map(\.supersetGroup)
                let labels = SetFlow.supersetLabels(groups)
                ForEach(Array(workout.sortedEntries.enumerated()), id: \.element.persistentModelID) { index, entry in
                    EntryCard(entry: entry, workout: workout, suggestWarmup: warm.contains(index),
                              superset: labels[index], partnerFollows: SetFlow.partnerFollows(index: index, groups: groups),
                              focused: $focused,
                              swap: { swapping = entry }, show: { showingExercise = entry.exerciseId },
                              celebrate: { kinds in withAnimation(.spring) { celebration = kinds } })
                }
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    /// Main muscle groups the session trains, for the general warm-up.
    private var groups: Set<MuscleGroup> {
        Set(workout.sortedEntries.flatMap { model.exercises.exercise(id: $0.exerciseId)?.primaryGroups ?? [] })
    }

    private func elapsed(_ now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(workout.startedAt)))
        return Duration.seconds(seconds).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }

    private func finish() {
        model.finishWorkout(workout)
        finished = true
    }

    private func rateSession() {
        guard let id = workout.planDayId else { return }
        checkInDay = model.training.activePlan()?.sortedDays.first { $0.dayId == id }
    }
}

/// The general warm-up: light cardio and moves for the day's muscles. Ticking it folds it away.
private struct WarmupCard: View {
    @Environment(AppModel.self) private var model
    var workout: Workout
    var groups: Set<MuscleGroup>

    var body: some View {
        GlassCard {
            HStack {
                Label("Warm-up", systemImage: "flame").font(.headline)
                Spacer()
                Button {
                    workout.generalWarmupDone.toggle()
                    model.workoutDidChange()
                } label: {
                    Image(systemName: workout.generalWarmupDone ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(workout.generalWarmupDone ? Theme.mint : .secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(workout.generalWarmupDone ? Text("Warm-up done") : Text("Mark warm-up done"))
            }
            if !workout.generalWarmupDone {
                Text("About 5–8 minutes before the first set: warm muscles and joints work better and are less likely to get hurt.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(Warmup.moves(for: groups), id: \.self) { move in
                    HStack(spacing: 12) {
                        Image(systemName: move.symbol).foregroundStyle(Theme.mint).frame(width: 26)
                        Text(move.title)
                        Spacer()
                        Text(move.amount).font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

/// One exercise: target, last time, and its sets.
private struct EntryCard: View {
    @Environment(AppModel.self) private var model
    var entry: WorkoutEntry
    var workout: Workout
    var suggestWarmup: Bool
    /// Superset letter, and whether its partner comes next (no rest after this one's sets).
    var superset: String?
    var partnerFollows: Bool
    var focused: FocusState<Bool>.Binding
    var swap: () -> Void
    var show: () -> Void
    var celebrate: ([RecordKind]) -> Void
    @State private var plateTarget: Double?

    var body: some View {
        let sets = entry.sortedSets
        let records = model.workouts.records(in: entry)
        let showRIR = model.training.profile().showRIR
        let equipment = model.exercises.exercise(id: entry.exerciseId)?.equipment
        let hasWarmups = sets.contains { $0.kind == .warmup }
        GlassCard(padding: 14) {
            HStack(alignment: .top) {
                Button(action: show) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(TrainingText.exerciseName(entry.exerciseId, library: model.exercises))
                            .font(.headline).multilineTextAlignment(.leading)
                        Text("\(TrainingText.prescription(sets: entry.plannedSets, repsMin: entry.plannedRepsMin, reps: entry.plannedReps)) · rest \(entry.plannedRestSeconds.text) s")
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                Spacer()
                Menu {
                    Button { add(.working) } label: { Label("Add set", systemImage: "plus") }
                    Button { add(.drop) } label: { Label("Add drop set", systemImage: "arrow.down.right") }
                    if !hasWarmups {
                        Button { addWarmups() } label: { Label("Add warm-up sets", systemImage: "flame") }
                    }
                    if equipment == .barbell || equipment == .ezBar {
                        Button {
                            plateTarget = sets.first { $0.kind == .working && !$0.done }?.weight
                                ?? sets.first { $0.kind == .working }?.weight ?? 20
                        } label: { Label("Plate calculator", systemImage: "circle.grid.2x1") }
                    }
                    if !workout.isFinished {
                        Button(action: swap) { Label("Swap exercise", systemImage: "arrow.triangle.swap") }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title3)
                }
            }

            if let superset {
                HStack(spacing: 6) {
                    SupersetTag(letter: superset)
                    Group {
                        if partnerFollows {
                            Text("Go straight to the next exercise; rest after the last one.")
                        } else {
                            Text("Last of the superset: rest after each round.")
                        }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
            }
            if let last = lastTime { Text(last).font(.caption).foregroundStyle(.secondary) }
            if !workout.isFinished {
                let next = model.workouts.prescription(
                    for: entry.exerciseId,
                    plan: PlanTarget(sets: entry.plannedSets, repsMin: entry.plannedRepsMin, reps: entry.plannedReps),
                    catalog: model.exercises.catalog, before: workout.startedAt)
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Today: \(TrainingText.target(next, unit: model.profile.weightUnit))")
                            .font(.caption.weight(.semibold).monospacedDigit())
                        Text(TrainingText.reason(next.reason, unit: model.profile.weightUnit))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "chart.line.uptrend.xyaxis").foregroundStyle(Theme.mint)
                }
            }

            if suggestWarmup && !hasWarmups && !workout.isFinished {
                VStack(alignment: .leading, spacing: 6) {
                    Label("First heavy exercise for these muscles: do two lighter sets first — about half the weight × 8, then about 80% × 4.",
                          systemImage: "flame")
                        .font(.caption).foregroundStyle(Theme.amber)
                    Button("Add warm-up sets") { addWarmups() }
                        .font(.caption.weight(.semibold))
                        .disabled(entry.sortedSets.first { $0.kind == .working }?.weight == nil)
                }
            }

            HStack {
                Text(verbatim: "#").frame(width: 34, alignment: .leading)
                    .accessibilityLabel(Text("Set"))
                Text(model.profile.weightUnit.title).frame(maxWidth: .infinity)
                Text("Reps").frame(maxWidth: .infinity)
                if showRIR { Text(verbatim: "RIR").frame(width: 40) }
                Image(systemName: "checkmark").frame(width: 40)
            }
            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)

            ForEach(Array(sets.enumerated()), id: \.element.persistentModelID) { index, set in
                SetRow(set: set, label: label(for: set, in: sets), rest: entry.plannedRestSeconds,
                       nextIsDrop: index + 1 < sets.count && sets[index + 1].kind == .drop,
                       partnerFollows: partnerFollows && set.kind != .warmup,
                       live: !workout.isFinished, records: index < records.count ? records[index] : [],
                       showRIR: showRIR, focused: focused, celebrate: celebrate)
            }

            Button { add(.working) } label: {
                Label("Add set", systemImage: "plus").font(.callout).frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
        }
        .sheet(isPresented: Binding(get: { plateTarget != nil }, set: { if !$0 { plateTarget = nil } })) {
            PlateSheet(target: plateTarget ?? 20)
        }
    }

    /// "Last time: 60 kg × 10, 9, 8".
    private var lastTime: String? {
        guard let last = model.workouts.lastEntry(for: entry.exerciseId, before: workout.startedAt) else { return nil }
        let working = last.sortedSets.filter { $0.kind == .working && $0.done }
        guard let first = working.first else { return nil }
        let unit = model.profile.weightUnit
        let reps = working.map { ($0.reps ?? 0).text }.joined(separator: L10n.isArabic ? "، " : ", ")
        let weight = first.weight.map { "\(unit.fromKg($0).decimals(1)) \(String(localized: unit.title)) × " } ?? ""
        return String(localized: "Last time: \(weight)\(reps)")
    }

    private func label(for set: WorkoutSet, in sets: [WorkoutSet]) -> String {
        switch set.kind {
        case .warmup: return String(localized: "W")
        case .drop: return String(localized: "D")
        case .working, .extra:
            let index = sets.filter { $0.kind == .working || $0.kind == .extra }.firstIndex { $0 === set } ?? 0
            return (index + 1).text
        }
    }

    private func add(_ kind: SetKind) {
        model.workouts.addSet(to: entry, kind: kind)
        model.workoutDidChange()
    }

    private func addWarmups() {
        model.workouts.addWarmups(to: entry)
        model.workoutDidChange()
    }
}

/// One set: weight, reps and a tick. Ticking a set starts the rest timer.
private struct SetRow: View {
    @Environment(AppModel.self) private var model
    @Bindable var set: WorkoutSet
    var label: String
    var rest: Int
    var nextIsDrop: Bool
    var partnerFollows: Bool
    var live: Bool
    /// Records this set beats (shown once it is ticked).
    var records: [RecordKind]
    var showRIR: Bool
    var focused: FocusState<Bool>.Binding
    var celebrate: ([RecordKind]) -> Void

    var body: some View {
        let unit = model.profile.weightUnit
        HStack {
            Text(label)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(set.kind == .warmup ? Theme.amber : set.kind == .drop ? Theme.sky : .primary)
                .frame(width: 34, alignment: .leading)
                .accessibilityLabel(Text(set.kind.title))
            TextField("–", value: Binding(get: { set.weight.map { unit.fromKg($0) } },
                                          set: { model.workouts.setWeight(set, $0.map { unit.toKg($0) }) }),
                      format: .number.precision(.fractionLength(0...2)).locale(L10n.locale))
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.center)
                .focused(focused)
                .padding(.vertical, 6)
                .background(.white.opacity(0.06), in: .rect(cornerRadius: 8))
                .accessibilityLabel(Text("Weight"))
            TextField("–", value: $set.reps, format: .number.locale(L10n.locale))
                .keyboardType(.numberPad)
                .multilineTextAlignment(.center)
                .focused(focused)
                .padding(.vertical, 6)
                .background(.white.opacity(0.06), in: .rect(cornerRadius: 8))
                .accessibilityLabel(Text("Reps"))
            if showRIR {
                if set.kind == .warmup {
                    Color.clear.frame(width: 40, height: 1)
                } else {
                    Menu {
                        Picker("Reps in reserve", selection: Binding(get: { set.rir ?? -1 }, set: { value in
                            set.rir = value < 0 ? nil : value
                            model.workoutDidChange()
                        })) {
                            Text("Not set").tag(-1)
                            ForEach(0...5, id: \.self) { Text(rirLabel($0)).tag($0) }
                        }
                    } label: {
                        Text(set.rir.map(\.text) ?? "–")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(RIRStyle.color(set.rir))
                            .frame(width: 40, height: 32)
                            .background(RIRStyle.color(set.rir).opacity(set.rir == nil ? 0.06 : 0.18),
                                        in: .rect(cornerRadius: 8))
                    }
                    .accessibilityLabel(Text("Reps in reserve"))
                }
            }
            Button(action: toggle) {
                Image(systemName: set.done ? (records.isEmpty ? "checkmark.circle.fill" : "trophy.circle.fill") : "circle")
                    .font(.title2)
                    .foregroundStyle(set.done ? (records.isEmpty ? Theme.mint : Theme.amber) : .secondary)
            }
            .buttonStyle(.plain)
            .frame(width: 40)
            .accessibilityLabel(set.done ? Text("Set done") : Text("Mark set done"))
            .sensoryFeedback(.success, trigger: set.done) { _, new in new }
        }
        .opacity(set.done ? 0.75 : 1)
        .contextMenu {
            ForEach(SetKind.allCases.filter { $0 != set.kind }, id: \.self) { kind in
                Button { set.kind = kind; model.workoutDidChange() } label: { Text("Make it: \(String(localized: kind.title))") }
            }
            Button(role: .destructive) {
                model.workouts.remove(set)
                model.workoutDidChange()
            } label: {
                Label("Remove set", systemImage: "trash")
            }
        }
    }

    private func rirLabel(_ value: Int) -> String {
        switch value {
        case 0: String(localized: "0 — nothing left")
        case 5: String(localized: "5 or more — easy")
        default: String(localized: "\(value.text) more possible")
        }
    }

    private func toggle() {
        focused.wrappedValue = false
        let done = !set.done
        model.workouts.setDone(set, done)
        model.workoutDidChange()
        guard live else { return }
        if done, !records.isEmpty { celebrate(records) }
        if done {
            model.restTimer.start(seconds: SetFlow.rest(after: set.kind, nextIsDrop: nextIsDrop,
                                                        partnerFollows: partnerFollows, plannedRest: rest),
                                  info: model.restInfo(after: set))
        } else {
            model.restTimer.stop()
        }
    }
}

/// The countdown between sets, pinned to the bottom of the workout.
struct RestTimerBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let timer = model.restTimer
        if timer.isRunning {
            TimelineView(.periodic(from: .now, by: 0.5)) { context in
                let left = timer.remaining(at: context.date)
                HStack(spacing: 12) {
                    ZStack {
                        Circle().stroke(.white.opacity(0.12), lineWidth: 4)
                        Circle()
                            .trim(from: 0, to: timer.total > 0 ? CGFloat(left) / CGFloat(timer.total) : 0)
                            .stroke(left == 0 ? Theme.amber : Theme.mint, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    .frame(width: 34, height: 34)
                    VStack(alignment: .leading, spacing: 0) {
                        (left == 0 ? Text("Rest is over") : Text("Rest")).font(.caption).foregroundStyle(.secondary)
                        Text(Duration.seconds(left).formatted(.time(pattern: .minuteSecond)))
                            .font(.title3.weight(.semibold).monospacedDigit())
                    }
                    Spacer()
                    Button("−15") { timer.adjust(by: -15) }.buttonStyle(.glass)
                        .accessibilityLabel(Text("15 seconds less"))
                    Button("+15") { timer.adjust(by: 15) }.buttonStyle(.glass)
                        .accessibilityLabel(Text("15 seconds more"))
                    Button { timer.stop() } label: { Image(systemName: "xmark") }
                        .buttonStyle(.glass)
                        .accessibilityLabel(Text("Skip rest"))
                }
                .padding(12)
                .glassEffect(.regular, in: .rect(cornerRadius: 22))
                .padding(.horizontal, 12)
                .padding(.bottom, 4)
                .sensoryFeedback(.warning, trigger: left == 0) { _, new in new }
            }
        }
    }
}

/// After finishing: how it went, and a way to rate the session.
private struct WorkoutSummary: View {
    @Environment(AppModel.self) private var model
    var workout: Workout
    var rate: () -> Void
    var close: () -> Void

    var body: some View {
        let record = model.workouts.record(of: workout)
        let unit = model.profile.weightUnit
        let minutes = Int(((workout.endedAt ?? .now).timeIntervalSince(workout.startedAt) / 60).rounded())
        let status = WorkoutLog.status(record)
        ScrollView {
            VStack(spacing: 16) {
                Image(systemName: status == .done ? "checkmark.seal.fill" : "checkmark.circle")
                    .font(.system(size: 54)).foregroundStyle(Theme.mint)
                    .padding(.top, 24)
                (status == .done ? Text("Workout done") : Text("Workout saved")).font(.title2.weight(.semibold))
                let found = newRecords
                if !found.isEmpty {
                    GlassCard {
                        Label("New records", systemImage: "trophy.fill").font(.headline).foregroundStyle(Theme.amber)
                        ForEach(Array(found.enumerated()), id: \.offset) { _, item in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(TrainingText.exerciseName(item.exerciseId, library: model.exercises)).font(.subheadline.weight(.semibold))
                                Text(item.kinds.map { String(localized: $0.title) }.formatted(.list(type: .and).locale(L10n.locale)))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                GlassCard {
                    LabeledContent("Time", value: String(localized: "\(minutes.text) min"))
                    LabeledContent("Sets", value: WorkoutLog.doneHardSets(record).text)
                    LabeledContent("Volume", value: "\(unit.fromKg(WorkoutLog.volume(record)).decimals(0)) \(String(localized: unit.title))")
                    LabeledContent("Check-in", value: String(localized: status.title))
                }
                Text("Protein and sleep do the rebuilding now. Rating the effort helps the coach plan the next sessions.")
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                if workout.planDayId != nil {
                    Button(action: rate) {
                        Label("Rate effort and soreness", systemImage: "gauge.with.dots.needle.50percent")
                            .frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(GradientButtonStyle())
                }
                Button(action: close) { Text("Done").frame(maxWidth: .infinity) }
                    .buttonStyle(.glass)
            }
            .padding(16)
        }
    }

    /// Exercises that set a record today, with the kinds (done sets only).
    private var newRecords: [(exerciseId: String, kinds: [RecordKind])] {
        workout.sortedEntries.compactMap { entry in
            let sets = entry.sortedSets
            let records = model.workouts.records(in: entry)
            var kinds: [RecordKind] = []
            for (i, set) in sets.enumerated() where set.done && i < records.count {
                for kind in records[i] where !kinds.contains(kind) { kinds.append(kind) }
            }
            return kinds.isEmpty ? nil : (entry.exerciseId, RecordKind.allCases.filter(kinds.contains))
        }
    }
}

/// The short "new record" banner after ticking a set that beats a best.
private struct RecordBanner: View {
    var kinds: [RecordKind]

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "trophy.fill").font(.title2).foregroundStyle(Theme.amber)
                .symbolEffect(.bounce, value: kinds)
            VStack(alignment: .leading, spacing: 0) {
                Text("New record!").font(.headline)
                Text(kinds.map { String(localized: $0.title) }.formatted(.list(type: .and).locale(L10n.locale)))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .glassEffect(.regular, in: .capsule)
        .accessibilityElement(children: .combine)
    }
}
