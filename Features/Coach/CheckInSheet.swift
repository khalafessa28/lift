import SwiftUI

/// How a planned session went (SPEC §19.4): status, effort, soreness, a note, and the Health workout it matches.
struct CheckInSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var day: PlanDay

    @State private var status: CheckInStatus = .done
    @State private var effort: Double = 7
    @State private var soreness = 1
    @State private var note = ""
    @State private var workoutId: String?
    @State private var existing: SessionCheckIn?
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("How did it go?", selection: $status) {
                        ForEach(CheckInStatus.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text(TrainingText.title(of: day, library: model.exercises))
                }

                if status != .missed {
                    Section {
                        HStack {
                            Slider(value: $effort, in: 1...10, step: 1)
                            Text("\(Int(effort).text)/\(10.text)").monospacedDigit().frame(minWidth: 44)
                        }
                    } header: {
                        Text("Effort")
                    } footer: {
                        Text("1 = very easy, 10 = nothing left.")
                    }

                    Section {
                        Picker("Soreness", selection: $soreness) {
                            ForEach(0...3, id: \.self) { Text(SorenessText.title($0)).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    } header: {
                        Text("Soreness now")
                    } footer: {
                        Text("High soreness twice in a row suggests an extra rest day.")
                    }

                    if !model.workoutsToday.isEmpty {
                        Section("Health workout") {
                            Picker("Workout", selection: $workoutId) {
                                Text("Not linked").tag(String?.none)
                                ForEach(model.workoutsToday) { w in
                                    Text(workoutLabel(w)).tag(Optional(w.id))
                                }
                            }
                        }
                    }
                }

                Section("Note") {
                    TextField("Optional", text: $note, axis: .vertical).lineLimit(1...4)
                }

                if let existing {
                    Section {
                        Button("Delete check-in", role: .destructive) {
                            model.deleteCheckIn(existing)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(Text("Check in"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
            }
            .onAppear(perform: load)
        }
    }

    private func workoutLabel(_ w: HealthWorkout) -> String {
        let time = w.start.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(L10n.locale))
        let minutes = Int((w.duration / 60).rounded())
        return String(localized: "\(time) · \(minutes.text) min · \(w.source)")
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let row = model.training.checkIns(on: .now).first(where: { $0.planDayId == day.dayId }) {
            existing = row
            status = row.status
            effort = Double(row.effort ?? 7)
            soreness = row.soreness ?? 1
            note = row.note
            workoutId = row.healthWorkoutId
        } else {
            workoutId = model.workoutsToday.first?.id
        }
    }

    private func save() {
        let trained = status != .missed
        model.saveCheckIn(CheckInRecord(
            date: existing?.date ?? .now, planDayId: day.dayId, kind: day.kind, title: day.title, status: status,
            effort: trained ? Int(effort) : nil, soreness: trained ? soreness : nil,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            healthWorkoutId: trained ? workoutId : nil))
        dismiss()
    }
}

/// The recovery advice for today, when there is any.
struct RecoveryCard: View {
    var advice: [RecoveryAdvice]

    var body: some View {
        GlassCard {
            Label("Recovery", systemImage: "heart.text.square").font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(advice, id: \.self) { item in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: item.symbol).font(.title3).foregroundStyle(Theme.mint).frame(width: 30)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title).font(.headline)
                        Text(item.text).font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}
