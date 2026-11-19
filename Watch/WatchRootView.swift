import SwiftUI

/// Today's session from the phone, or the rest day and the next session (SPEC phase 2W #1).
struct WatchRootView: View {
    @Environment(WatchStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    /// Refreshed when the app comes back, so the screen follows the date.
    @State private var now = Date.now
    @State private var resuming = false

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(Text(verbatim: "Lift"))
                .navigationDestination(for: WatchPlan.Session.self) { SessionView(session: $0, unit: store.plan?.unit ?? .kg) }
        }
        .fullScreenCover(isPresented: $resuming) {
            NavigationStack { WorkoutView() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { now = .now }
        }
    }

    @ViewBuilder
    private var content: some View {
        if let plan = store.plan {
            let today = plan.day(on: now)
            List {
                if store.active != nil {
                    Button { resuming = true } label: {
                        Label("Resume workout", systemImage: "play.fill")
                    }
                    .foregroundStyle(.tint)
                }
                if let today {
                    if today.sessions.isEmpty {
                        restDay
                    } else {
                        Section {
                            ForEach(today.sessions, id: \.planDayId) { session in
                                NavigationLink(value: session) { SessionRow(session: session) }
                                    .accessibilityIdentifier("session-\(session.planDayId)")
                            }
                        } header: {
                            Text("Today")
                        }
                    }
                } else {
                    Text("Open Lift on your iPhone to update the plan.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if let next = plan.next(after: now) {
                    Section {
                        NavigationLink(value: next.session) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(WatchFormat.weekdayName(next.day.weekday)).font(.caption).foregroundStyle(.secondary)
                                Text(next.session.title).font(.headline)
                            }
                        }
                    } header: {
                        Text("Next session")
                    }
                }
            }
        } else {
            placeholder
        }
    }

    private var restDay: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Rest day", systemImage: "moon.zzz").font(.headline)
            Text("Rest is when muscles rebuild: sleep well and reach your protein today.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var placeholder: some View {
        VStack(spacing: 8) {
            Image(systemName: "dumbbell.fill")
                .font(.title2)
                .foregroundStyle(.tint)
            Text("No workout yet")
                .font(.headline)
            Text("Today's workout from your iPhone plan will appear here.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }
}

/// A session in the list: title, how many exercises and minutes, and whether it is already logged.
struct SessionRow: View {
    @Environment(WatchStore.self) private var store
    var session: WatchPlan.Session

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(session.title).font(.headline)
            if session.logged {
                Label("Workout logged", systemImage: "checkmark.seal.fill")
                    .font(.caption).foregroundStyle(.tint)
                    .accessibilityIdentifier("loggedBadge")
                if let last = store.lastFinished, last.workout.planDayId == session.planDayId, last.healthWorkoutId != nil {
                    Label("Saved to Health", systemImage: "heart.fill")
                        .font(.caption2).foregroundStyle(.secondary)
                        .accessibilityIdentifier("savedToHealth")
                }
            } else if session.kind == .gym {
                Text(summary).font(.caption).foregroundStyle(.secondary)
            } else if let minutes = session.minutes {
                Text("\(WatchFormat.number(minutes)) min").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var summary: String {
        let count = String(localized: "\(WatchFormat.number(session.exercises.count)) exercises")
        guard let minutes = session.minutes else { return count }
        return count + WatchFormat.separator + String(localized: "\(WatchFormat.number(minutes)) min")
    }
}

/// The exercises of a session with their targets, and starting or resuming it.
struct SessionView: View {
    @Environment(WatchStore.self) private var store
    @Environment(WorkoutSessionManager.self) private var health
    @Environment(\.dismiss) private var dismiss
    var session: WatchPlan.Session
    var unit: WeightUnit
    @State private var logging = false

    var body: some View {
        let labels = SetFlow.supersetLabels(session.exercises.map(\.entry.supersetGroup))
        List {
            if session.exercises.isEmpty {
                Text(session.title)
            } else if store.active?.workout.planDayId == session.planDayId {
                Button { logging = true } label: {
                    Label("Resume workout", systemImage: "play.fill")
                }
                .foregroundStyle(.tint)
            } else if store.active == nil {
                Button {
                    store.startWorkout(session)
                    logging = true
                    Task { await health.start() }
                } label: {
                    Label("Start workout", systemImage: "play.fill")
                }
                .foregroundStyle(.tint)
                .accessibilityIdentifier("startWorkout")
            }
            ForEach(Array(session.exercises.enumerated()), id: \.offset) { index, exercise in
                ExerciseRow(exercise: exercise, superset: labels[index], unit: unit)
            }
        }
        .navigationTitle(Text(verbatim: session.title))
        .fullScreenCover(isPresented: $logging, onDismiss: {
            // Finished or discarded: back to today.
            if store.active == nil { dismiss() }
        }) {
            NavigationStack { WorkoutView() }
        }
    }
}

struct ExerciseRow: View {
    var exercise: WatchPlan.Exercise
    var superset: String?
    var unit: WeightUnit

    /// "3 × 11–10 · 60 kg".
    private func target(_ working: [LoggedSet]) -> String {
        let sets = WatchFormat.sets(working.compactMap(\.reps))
        guard let weight = working.first?.weight else { return sets }
        return sets + WatchFormat.separator + WatchFormat.weight(weight, unit: unit)
    }

    var body: some View {
        let working = exercise.entry.workingSets
        let warmups = exercise.entry.sets.filter { $0.kind == .warmup }.count
        VStack(alignment: .leading, spacing: 3) {
            if let superset {
                Text("Superset \(superset)").font(.caption2.weight(.semibold)).foregroundStyle(.tint)
            }
            Text(exercise.name).font(.headline)
            Text(target(working))
                .font(.callout.monospacedDigit())
            if warmups > 0 {
                Text("Warm-up sets: \(WatchFormat.number(warmups))").font(.caption2).foregroundStyle(.secondary)
            }
            if let best = exercise.best, let weight = best.weight, let reps = best.reps {
                Text("Best: \(WatchFormat.weight(weight, unit: unit)) × \(WatchFormat.number(reps))")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

#Preview {
    WatchRootView().environment(WatchStore()).environment(WorkoutSessionManager())
}
