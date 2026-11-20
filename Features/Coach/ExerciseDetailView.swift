import SwiftUI

/// One exercise: the two photos (start and end position), muscles, how to do it, tips, and how it
/// serves the goal (SPEC §19, phase 1B #4).
struct ExerciseDetailView: View {
    @Environment(AppModel.self) private var model
    var exerciseId: String
    /// Set when opened from a plan day: the exercise can then be swapped in place.
    var planItem: PlanExercise? = nil
    @State private var frame = 0
    @State private var swapping: PlanExercise?
    @State private var editing: PlanExercise?

    var body: some View {
        let arabic = L10n.isArabic
        if let ex = model.exercises.exercise(id: exerciseId) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    photos(ex)
                        .id(ex.id)

                    VStack(alignment: .leading, spacing: 8) {
                        Text(ex.name(arabic: arabic)).font(.title2.weight(.semibold))
                        if arabic { Text(ex.nameEn).font(.subheadline).foregroundStyle(.secondary) }
                        HStack(spacing: 8) {
                            Pill(text: String(localized: ex.equipment.title), symbol: ex.equipment.symbol, tint: Theme.sky)
                            Pill(text: ex.isCompound ? String(localized: "Compound") : String(localized: "Isolation"),
                                 symbol: ex.isCompound ? "square.stack.3d.up" : "scope", tint: Theme.frost)
                        }
                    }

                    if let planItem {
                        GlassCard {
                            Label("In your plan", systemImage: "calendar").font(.headline)
                            Text("\(TrainingText.prescription(sets: planItem.sets, repsMin: planItem.repsMin, reps: planItem.reps)) · rest \(planItem.restSeconds.text) s")
                                .font(.callout.monospacedDigit())
                            let next = model.workouts.prescription(
                                for: ex.id, plan: PlanTarget(sets: planItem.sets, repsMin: planItem.repsMin, reps: planItem.reps),
                                catalog: model.exercises.catalog)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Next session: \(TrainingText.target(next, unit: model.profile.weightUnit))")
                                    .font(.subheadline.weight(.semibold).monospacedDigit())
                                Text(TrainingText.reason(next.reason, unit: model.profile.weightUnit))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            HStack(spacing: 10) {
                                Button { editing = planItem } label: {
                                    Label("Sets and reps", systemImage: "slider.horizontal.3")
                                        .frame(maxWidth: .infinity).padding(.vertical, 4)
                                }
                                Button { swapping = planItem } label: {
                                    Label("Swap", systemImage: "arrow.triangle.swap")
                                        .frame(maxWidth: .infinity).padding(.vertical, 4)
                                }
                            }
                            .buttonStyle(.glass)
                        }
                    }

                    StrengthCard(exerciseId: ex.id)

                    GlassCard {
                        Label("Muscles worked", systemImage: "figure.arms.open").font(.headline)
                        LabeledContent { Text(muscleList(ex.primaryMuscles)).multilineTextAlignment(.trailing) } label: {
                            Text("Main")
                        }
                        if !ex.secondaryMuscles.isEmpty {
                            LabeledContent { Text(muscleList(ex.secondaryMuscles)).multilineTextAlignment(.trailing) } label: {
                                Text("Also")
                            }
                        }
                    }

                    GlassCard {
                        Label("How to do it", systemImage: "list.number").font(.headline)
                        ForEach(Array((arabic ? ex.howToAr : ex.howToEn).enumerated()), id: \.offset) { index, step in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text((index + 1).text)
                                    .font(.subheadline.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(Theme.mint)
                                    .frame(width: 20)
                                Text(step).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }

                    let cues = arabic ? ex.cuesAr : ex.cuesEn
                    if !cues.isEmpty {
                        GlassCard {
                            Label("Tips", systemImage: "checkmark.seal").font(.headline)
                            ForEach(cues, id: \.self) { cue in
                                Label(cue, systemImage: "checkmark").font(.callout)
                            }
                        }
                    }

                    GlassCard {
                        Label("How this serves your goal", systemImage: "target").font(.headline)
                        Text(arabic ? ex.goalAr : ex.goalEn).fixedSize(horizontal: false, vertical: true)
                    }

                    let inSession = Set(planItem?.day?.sortedItems.map(\.exerciseId) ?? [])
                    let alternatives = model.exercises.alternatives(to: ex.id, excluding: inSession, limit: 4)
                    if !alternatives.isEmpty {
                        SectionTitle(title: "Works the same muscles")
                        Group {
                            if planItem == nil {
                                Text("Alternatives for when the equipment is taken or the exercise is too hard.")
                            } else {
                                Text("Alternatives for when the equipment is taken or the exercise is too hard. “Use” puts one in the plan; sets, reps and rest stay the same.")
                            }
                        }
                        .font(.caption).foregroundStyle(.secondary)
                        ForEach(alternatives) { alt in
                            HStack(spacing: 8) {
                                NavigationLink(value: CoachRoute.exercise(alt.id)) {
                                    ExerciseRow(exercise: alt)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(.plain)
                                if let planItem {
                                    Button("Use") { model.swapExercise(planItem, to: alt.id) }
                                        .buttonStyle(.glass)
                                        .accessibilityHint(Text("Replaces the exercise in the plan"))
                                }
                            }
                            .padding(10)
                            .glassEffect(.regular, in: .rect(cornerRadius: 16))
                        }
                    }

                    Text("Photos: free-exercise-db (public domain).")
                        .font(.caption2).foregroundStyle(.tertiary)
                }
                .padding(16)
            }
            .background(AssistantBackground())
            .navigationTitle(Text(ex.name(arabic: arabic)))
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $swapping) { SwapExerciseSheet(item: $0) }
            .sheet(item: $editing) { PrescriptionSheet(item: $0) }
            .task(id: ex.id) {
                frame = 0
                // Alternate start and end positions, like a slow animation.
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1.4))
                    withAnimation(.easeInOut(duration: 0.4)) { frame = (frame + 1) % max(1, ex.images.count) }
                }
            }
        } else {
            ContentUnavailableView("Exercise not found", systemImage: "questionmark.circle")
        }
    }

    private func photos(_ ex: LibraryExercise) -> some View {
        ZStack {
            ForEach(Array(ex.images.enumerated()), id: \.offset) { index, name in
                ExerciseImage(name: name).opacity(index == frame ? 1 : 0)
            }
        }
        .aspectRatio(850.0 / 567.0, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .clipShape(.rect(cornerRadius: 20))
        .accessibilityLabel(Text("Start and end positions"))
    }
}

/// One class type: what it is, how hard, which muscles it loads.
struct ClassDetailView: View {
    @Environment(AppModel.self) private var model
    var classId: String

    var body: some View {
        let arabic = L10n.isArabic
        if let item = model.exercises.gymClass(id: classId) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(item.name(arabic: arabic)).font(.title2.weight(.semibold))
                    Pill(text: String(localized: item.intensity.title), symbol: "flame", tint: item.intensity.tint)
                    GlassCard {
                        Text(arabic ? item.descriptionAr : item.descriptionEn).fixedSize(horizontal: false, vertical: true)
                    }
                    if !item.muscles.isEmpty {
                        GlassCard {
                            Label("Muscles worked", systemImage: "figure.arms.open").font(.headline)
                            Text(muscleList(item.muscles))
                        }
                    }
                    GlassCard {
                        Label("Recovery", systemImage: "bed.double").font(.headline)
                        Text(recoveryNote(item.intensity)).font(.callout)
                    }
                }
                .padding(16)
            }
            .background(AssistantBackground())
            .navigationTitle(Text(item.name(arabic: arabic)))
            .navigationBarTitleDisplayMode(.inline)
        } else {
            ContentUnavailableView("Class not found", systemImage: "questionmark.circle")
        }
    }

    private func recoveryNote(_ intensity: ClassIntensity) -> String {
        switch intensity {
        case .hard: String(localized: "A hard session: the muscles it loads need a day before training them hard again.")
        case .moderate: String(localized: "A moderate session: fine the day after a gym day, but not right before heavy legs.")
        case .light: String(localized: "A light session: it counts as active rest and helps recovery.")
        }
    }
}
