import SwiftUI

/// Past workouts, newest first (SPEC §4, phase 2 #1). Open one to fix a typo; swipe to delete.
struct WorkoutHistoryView: View {
    @Environment(AppModel.self) private var model
    @State private var opened: Workout?
    @State private var deleting: Workout?

    var body: some View {
        let _ = model.revision
        let workouts = model.workouts.finished()
        List {
            Section {
                ActivityHeatmap(weeks: 26)
            }
            .listRowBackground(Color.clear)
            if workouts.isEmpty {
                ContentUnavailableView("No workouts yet", systemImage: "dumbbell",
                                       description: Text("Start today's session from the Training tab; every set you tick is kept here."))
                    .listRowBackground(Color.clear)
            }
            ForEach(workouts, id: \.persistentModelID) { workout in
                Button { opened = workout } label: { WorkoutRow(workout: workout) }
                    .buttonStyle(.plain)
                    .swipeActions {
                        Button(role: .destructive) { deleting = workout } label: { Label("Delete", systemImage: "trash") }
                    }
            }
        }
        .scrollContentBackground(.hidden)
        .background(AssistantBackground())
        .navigationTitle(Text("Workout history"))
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $opened) { WorkoutView(workout: $0) }
        .confirmationDialog("Delete this workout?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let deleting { model.deleteWorkout(deleting) }
                deleting = nil
            }
        } message: {
            Text("Its sets are removed for good; the check-in stays.")
        }
    }
}

struct WorkoutRow: View {
    @Environment(AppModel.self) private var model
    var workout: Workout

    var body: some View {
        let record = model.workouts.record(of: workout)
        let unit = model.profile.weightUnit
        let minutes = Int(((workout.endedAt ?? workout.startedAt).timeIntervalSince(workout.startedAt) / 60).rounded())
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(workout.title.isEmpty ? String(localized: "Workout") : workout.title).font(.headline)
                Spacer()
                Text(workout.startedAt.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(L10n.locale)))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text("Sets: \(WorkoutLog.doneHardSets(record).text) · \(minutes.text) min · \(unit.fromKg(WorkoutLog.volume(record)).decimals(0)) \(String(localized: unit.title))")
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }
}
