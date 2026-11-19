import SwiftUI

/// Logging a workout on the watch (SPEC phase 2W #2–3): the current set, or the rest before the next one.
struct WorkoutView: View {
    @Environment(WatchStore.self) private var store
    @Environment(WorkoutSessionManager.self) private var health
    @Environment(\.dismiss) private var dismiss
    @State private var showSets = false
    @State private var confirmFinish = false
    @State private var finishRequested = false

    var body: some View {
        Group {
            if let active = store.active {
                if let end = active.restEnd, end > .now {
                    RestView(end: end, next: active.position.map { label(active, $0) })
                } else if let position = active.position, !active.isAllDone {
                    SetView(active: active, position: position, unit: store.plan?.unit ?? .kg)
                        .id(position)
                } else {
                    allDone
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showSets = true } label: { Image(systemName: "list.bullet") }
                    .accessibilityLabel(Text("All sets"))
                    .accessibilityIdentifier("allSets")
            }
        }
        .sheet(isPresented: $showSets, onDismiss: {
            // Ask only once the list is gone, or the question never shows.
            if finishRequested {
                finishRequested = false
                confirmFinish = true
            }
        }) { SetListView(finishRequested: $finishRequested) }
        .confirmationDialog(Text("Finish workout?"), isPresented: $confirmFinish) {
            Button("Finish workout") { finish() }
                .accessibilityIdentifier("confirmFinish")
            Button("Discard workout", role: .destructive) {
                health.discard()
                store.discardWorkout()
                dismiss()
            }
        }
    }

    private var allDone: some View {
        ScrollView {
        VStack(spacing: 8) {
            WorkoutHeader()
            Image(systemName: "checkmark.seal.fill").font(.title).foregroundStyle(.tint)
            Text("All sets done").font(.headline)
            Button("Finish workout") { finish() }
                .buttonStyle(.borderedProminent)
        }
        }
    }

    /// Ends the Health session (saving the workout there), then hands the workout to the phone.
    private func finish() {
        Task {
            let id = await health.end()
            store.finishWorkout(healthWorkoutId: id)
            dismiss()
        }
    }

    private func label(_ active: ActiveWorkout, _ p: SetPosition) -> String {
        active.names.indices.contains(p.entry) ? active.names[p.entry] : ""
    }
}

/// One set: weight and reps filled in from the target, the Digital Crown changes the selected one, ✓ ticks it.
struct SetView: View {
    @Environment(WatchStore.self) private var store
    var active: ActiveWorkout
    var position: SetPosition
    var unit: WeightUnit

    enum Field { case weight, reps }
    @State private var field: Field = .reps
    @State private var weight: Double = 0
    @State private var reps: Double = 0
    @FocusState private var focused: Bool
    @State private var showPlates = false

    var body: some View {
        let entry = active.workout.entries[position.entry]
        let set = entry.sets[position.set]
        let labels = SetFlow.supersetLabels(active.workout.entries.map(\.supersetGroup))
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                WorkoutHeader()
                if let letter = labels[position.entry] {
                    Text("Superset \(letter)").font(.caption2.weight(.semibold)).foregroundStyle(.tint)
                }
                Text(active.names[position.entry]).font(.headline).lineLimit(2)
                Text(setTitle(set, entry: entry)).font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    valueBox(title: Text("Weight"), value: weight > 0 ? WatchFormat.weight(weight, unit: unit) : "—",
                             selected: field == .weight) { field = .weight }
                    valueBox(title: Text("Reps"), value: WatchFormat.number(Int(reps)), selected: field == .reps) { field = .reps }
                }
                .focusable()
                .focused($focused)
                .digitalCrownRotation(field == .weight ? $weight : $reps,
                                      from: 0, through: field == .weight ? 500 : 100,
                                      by: field == .weight ? 2.5 : 1, sensitivity: .low,
                                      isContinuous: false, isHapticFeedbackEnabled: true)
                Button {
                    store.update(position, weight: weight > 0 ? weight : nil, reps: Int(reps))
                    store.complete(position)
                } label: {
                    Label("Done", systemImage: "checkmark").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("completeSet")
                if set.kind != .warmup, weight > 0 {
                    Button { showPlates = true } label: {
                        Label("Plates", systemImage: "circle.grid.2x1")
                    }
                    .accessibilityIdentifier("platesButton")
                    .font(.caption2)
                    .buttonStyle(.bordered)
                }
                HStack {
                    Button { store.addSet(to: position.entry, kind: .working) } label: {
                        Label("Add set", systemImage: "plus")
                    }
                    Button { store.addSet(to: position.entry, kind: .drop) } label: {
                        Label("Drop set", systemImage: "arrow.down.right")
                    }
                    .accessibilityIdentifier("dropSet")
                }
                .font(.caption2)
                .buttonStyle(.bordered)
            }
        }
        .sheet(isPresented: $showPlates) {
            PlatesView(target: weight, bar: store.plan?.barKg ?? 20,
                       plates: store.plan?.plates ?? PlateCalculator.standardPlates)
        }
        .onAppear {
            weight = set.weight ?? 0
            reps = Double(set.reps ?? entry.plannedRepsMin)
            field = set.weight == nil && set.kind != .warmup ? .weight : .reps
            focused = true
        }
        .onChange(of: weight) { _, new in store.update(position, weight: new > 0 ? new : nil, reps: Int(reps)) }
        .onChange(of: reps) { _, new in store.update(position, weight: weight > 0 ? weight : nil, reps: Int(new)) }
    }

    private func setTitle(_ set: LoggedSet, entry: LoggedEntry) -> String {
        switch set.kind {
        case .warmup: return String(localized: "Warm-up")
        case .drop: return String(localized: "Drop set")
        case .working, .extra:
            let index = entry.sets[...position.set].filter { $0.kind == .working || $0.kind == .extra }.count
            let total = entry.sets.filter { $0.kind == .working || $0.kind == .extra }.count
            return String(localized: "Set \(WatchFormat.number(index)) of \(WatchFormat.number(total))")
        }
    }

    private func valueBox(title: Text, value: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                title.font(.caption2).foregroundStyle(.secondary)
                Text(value).font(.title3.monospacedDigit().weight(.semibold)).minimumScaleFactor(0.6).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(selected ? Color.accentColor.opacity(0.3) : Color.gray.opacity(0.2), in: .rect(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(selected ? Color.accentColor : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
    }
}

/// The rest between sets: a countdown with ±15 s and skip.
struct RestView: View {
    @Environment(WatchStore.self) private var store
    var end: Date
    var next: String?

    var body: some View {
        ScrollView {
        VStack(spacing: 6) {
            WorkoutHeader()
            Text("Rest").font(.caption).foregroundStyle(.secondary)
            Text(timerInterval: Date.now...max(end, .now), countsDown: true)
                .font(.system(size: 44, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(.tint)
            if let next, !next.isEmpty {
                Text("Next: \(next)").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            HStack {
                Button { store.adjustRest(by: -RestClock.adjustStep) } label: {
                    Text(verbatim: WatchFormat.signedSeconds(-Int(RestClock.adjustStep)))
                }
                Button { store.adjustRest(by: RestClock.adjustStep) } label: {
                    Text(verbatim: WatchFormat.signedSeconds(Int(RestClock.adjustStep)))
                }
                    .accessibilityIdentifier("restPlus")
            }
            Button("Skip rest") { store.skipRest() }
                .font(.footnote)
                .accessibilityIdentifier("skipRest")
        }
        }
        // Leaves the countdown when the rest is over.
        .task(id: end) {
            let wait = end.timeIntervalSinceNow
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            if !Task.isCancelled { store.skipRest() }
        }
    }
}

/// Every set of the workout, to jump to one, plus finishing.
struct SetListView: View {
    @Environment(WatchStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Binding var finishRequested: Bool

    var body: some View {
        List {
            Button("Finish workout") {
                finishRequested = true
                dismiss()
            }
            .foregroundStyle(.tint)
            .accessibilityIdentifier("finishFromList")
            if let active = store.active {
                ForEach(Array(active.workout.entries.enumerated()), id: \.offset) { e, entry in
                    Section {
                        ForEach(Array(entry.sets.enumerated()), id: \.offset) { s, set in
                            Button {
                                store.select(SetPosition(entry: e, set: s))
                                dismiss()
                            } label: {
                                HStack {
                                    Image(systemName: set.done ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(set.done ? Color.accentColor : .secondary)
                                    Text(row(set, unit: store.plan?.unit ?? .kg)).monospacedDigit()
                                    if set.kind == .warmup { Text("W").font(.caption2).foregroundStyle(.secondary) }
                                    if set.kind == .drop { Text("D").font(.caption2).foregroundStyle(.secondary) }
                                }
                            }
                        }
                    } header: {
                        Text(active.names[e])
                    }
                }
            }
        }
    }

    private func row(_ set: LoggedSet, unit: WeightUnit) -> String {
        let reps = WatchFormat.number(set.reps ?? 0)
        guard let weight = set.weight else { return "× \(reps)" }
        return "\(WatchFormat.weight(weight, unit: unit)) × \(reps)"
    }
}

/// Heart rate and active energy from the Health session (SPEC phase 2W #4), when it runs.
struct LiveMetrics: View {
    @Environment(WorkoutSessionManager.self) private var health

    var body: some View {
        if health.isRunning {
            HStack(spacing: 10) {
                Label(health.heartRate.map { WatchFormat.number(Int($0.rounded())) } ?? "—", systemImage: "heart.fill")
                    .foregroundStyle(.red)
                Label(String(localized: "\(WatchFormat.number(Int(health.activeEnergy.rounded()))) kcal"), systemImage: "flame.fill")
                    .foregroundStyle(.orange)
            }
            .font(.caption2.monospacedDigit())
            .labelStyle(.titleAndIcon)
            .accessibilityIdentifier("liveMetrics")
        }
    }
}

/// "New record" after a set that beat one (SPEC §6, phase 2W #6).
struct RecordBanner: View {
    var kinds: [RecordKind]

    var body: some View {
        VStack(spacing: 1) {
            Label("New record", systemImage: "trophy.fill").font(.caption.weight(.semibold))
            Text(kinds.map { String(localized: title($0)) }.joined(separator: WatchFormat.separator))
                .font(.caption2).multilineTextAlignment(.center)
        }
        .foregroundStyle(.yellow)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("recordBanner")
        .padding(4)
        .background(Color.yellow.opacity(0.15), in: .rect(cornerRadius: 8))
    }

    private func title(_ kind: RecordKind) -> LocalizedStringResource {
        switch kind {
        case .heaviest: "Heaviest weight"
        case .repsAtWeight: "Most reps at this weight"
        case .estimatedMax: "Best estimated max"
        }
    }
}

/// Which plates go on each side of the bar (SPEC §7), with the owner's bar and plates from the phone.
struct PlatesView: View {
    @Environment(\.dismiss) private var dismiss
    @State var target: Double
    var bar: Double
    var plates: [PlateStock]

    var body: some View {
        let load = PlateCalculator.load(target: target, bar: bar, plates: plates)
        ScrollView {
            VStack(spacing: 6) {
                Text("Plate calculator").font(.headline)
                    .accessibilityIdentifier("platesTitle")
                Text(WatchFormat.weight(target, unit: .kg)).font(.title3.monospacedDigit())
                    .focusable()
                    .digitalCrownRotation($target, from: 0, through: 500, by: 2.5, sensitivity: .low,
                                          isContinuous: false, isHapticFeedbackEnabled: true)
                if load.perSide.isEmpty {
                    Text("The bar alone.").foregroundStyle(.secondary)
                } else {
                    Text("Each side").font(.caption2).foregroundStyle(.secondary)
                    Text(load.perSide.map { $0.formatted(.number.precision(.fractionLength(0...2))) }.joined(separator: " + "))
                        .font(.body.monospacedDigit()).multilineTextAlignment(.center)
                }
                Text("Bar: \(WatchFormat.weight(bar, unit: .kg))").font(.caption2).foregroundStyle(.secondary)
                if !load.isExact {
                    Text("Nearest: \(WatchFormat.weight(load.total, unit: .kg))").font(.caption2).foregroundStyle(.orange)
                }
                Button("Done") { dismiss() }
                    .accessibilityIdentifier("closePlates")
            }
        }
    }
}

/// Live heart rate and energy, and a record just set, above every workout screen.
struct WorkoutHeader: View {
    @Environment(WatchStore.self) private var store

    var body: some View {
        LiveMetrics()
        if !store.lastRecords.isEmpty {
            RecordBanner(kinds: store.lastRecords)
        }
    }
}
