import SwiftUI

/// The Training tab (SPEC §19): today's session or rest day, the week, the plan and the library.
struct TrainingView: View {
    @Environment(AppModel.self) private var model
    @State private var path = NavigationPath()
    @State private var showSetup = false
    @State private var showCoach = false
    @State private var resuming: Workout?

    var body: some View {
        let _ = model.revision
        let plan = model.training.activePlan()

        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 16) {
                    let advice = model.recoveryAdvice()
                    if !advice.isEmpty { RecoveryCard(advice: advice) }
                    if let active = model.workouts.active(),
                       !model.training.planDays(on: .now).contains(where: { $0.dayId == active.planDayId }) {
                        GlassCard {
                            Label("Workout in progress", systemImage: "figure.strengthtraining.traditional").font(.headline)
                            Text(active.title).font(.callout).foregroundStyle(.secondary)
                            Button { resuming = active } label: {
                                Label("Resume workout", systemImage: "play.fill").frame(maxWidth: .infinity).padding(.vertical, 4)
                            }
                            .buttonStyle(GradientButtonStyle())
                        }
                    }
                    if let plan {
                        TodaySessionCard(plan: plan)
                        WeekStrip(plan: plan)
                        Button { path.append(CoachRoute.plan) } label: {
                            entryRow(title: "My plan", subtitle: TrainingText.name(of: plan), symbol: "calendar")
                        }
                        .buttonStyle(.plain)
                    } else {
                        noPlanCard
                    }
                    Button { path.append(CoachRoute.history) } label: {
                        entryRow(title: "Workout history",
                                 subtitle: String(localized: "Workouts logged: \(model.workouts.finished().count.text)"),
                                 symbol: "clock.arrow.circlepath")
                    }
                    .buttonStyle(.plain)
                    Button { path.append(CoachRoute.library) } label: {
                        entryRow(title: "Exercise library",
                                 subtitle: String(localized: "\(model.exercises.exercises.count.text) exercises, \(model.exercises.classes.count.text) classes"),
                                 symbol: "books.vertical")
                    }
                    .buttonStyle(.plain)
                }
                .padding(16)
            }
            .background(AssistantBackground())
            .navigationTitle(Text("Training"))
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: CoachRoute.self) { route in
                CoachDestination(route: route)
            }
            .sheet(isPresented: $showSetup) { TrainingSetupView() }
            .sheet(isPresented: $showCoach) { CoachChatView() }
            .fullScreenCover(item: $resuming) { WorkoutView(workout: $0) }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { showCoach = true } label: {
                        Label("Coach", systemImage: "bubble.left.and.text.bubble.right")
                    }
                }
            }
        }
    }

    private var noPlanCard: some View {
        GlassCard {
            Label("Your training plan", systemImage: "figure.strengthtraining.traditional").font(.headline)
            Text("Tell the coach how many days you can train and whether you prefer the gym, classes or both — it builds a weekly plan for your goal.")
                .font(.callout).foregroundStyle(.secondary)
            Button { showCoach = true } label: {
                Label("Plan it with the coach", systemImage: "bubble.left.and.text.bubble.right")
                    .frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(GradientButtonStyle())
            Button { showSetup = true } label: {
                Text("Build my plan").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
        }
    }

    private func entryRow(title: LocalizedStringResource, subtitle: String, symbol: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.title3).foregroundStyle(Theme.mint).frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.forward").font(.footnote).foregroundStyle(.tertiary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
        .contentShape(.rect)
    }
}

/// Resolves a coach route to its screen.
struct CoachDestination: View {
    var route: CoachRoute

    var body: some View {
        switch route {
        case .library: ExerciseLibraryView()
        case .exercise(let id): ExerciseDetailView(exerciseId: id)
        case .gymClass(let id): ClassDetailView(classId: id)
        case .plan: PlanView()
        case .planDay(let id): PlanDayView(dayId: id)
        case .planExercise(let dayId, let order): PlanExerciseDetailView(dayId: dayId, order: order)
        case .history: WorkoutHistoryView()
        }
    }
}

/// Today's session, or the rest day and when the next session is.
struct TodaySessionCard: View {
    @Environment(AppModel.self) private var model
    var plan: TrainingPlan
    @State private var checkInDay: PlanDay?
    @State private var openWorkout: Workout?

    var body: some View {
        let _ = model.revision
        let library = model.exercises
        let today = model.training.planDays(on: .now).filter { $0.kind != .rest }
        GlassCard {
            Text("Today").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            if today.isEmpty {
                Label("Rest day", systemImage: "moon.zzz").font(.title3.weight(.semibold))
                if let next = nextSession() {
                    Text("Next: \(TrainingText.weekdayName(next.weekday)) — \(TrainingText.title(of: next, library: library))")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Text("Rest is when muscles rebuild: sleep well and reach your protein today.")
                    .font(.footnote).foregroundStyle(.secondary)
                offDayCheckIns(today: today)
            } else {
                let checkIns = model.training.checkIns(on: .now)
                ForEach(today) { day in
                    NavigationLink(value: CoachRoute.planDay(day.dayId)) {
                        PlanDaySummary(day: day)
                    }
                    .buttonStyle(.plain)
                    if day.kind == .gym { workoutRow(day) }
                    checkInRow(day, checkIn: checkIns.first { $0.planDayId == day.dayId }, primary: day.kind != .gym)
                }
                if checkIns.isEmpty, let workout = model.workoutsToday.first {
                    Label("Health recorded a workout today (\(workout.source), \(Int((workout.duration / 60).rounded()).text) min). Check in to link it.",
                          systemImage: "heart.fill")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .sheet(item: $checkInDay) { CheckInSheet(day: $0) }
        .fullScreenCover(item: $openWorkout) { WorkoutView(workout: $0) }
    }

    /// Check-ins recorded today for plan days that are not today's (a session moved to another day),
    /// so they can still be rated or removed.
    @ViewBuilder
    private func offDayCheckIns(today: [PlanDay]) -> some View {
        let rows = model.training.checkIns(on: .now).filter { row in
            !today.contains { $0.dayId == row.planDayId }
        }
        ForEach(rows) { row in
            if let day = plan.sortedDays.first(where: { $0.dayId == row.planDayId }) {
                Button { checkInDay = day } label: {
                    HStack {
                        Label {
                            Text("\(TrainingText.title(of: day, library: model.exercises)): \(String(localized: row.status.title))")
                        } icon: {
                            Image(systemName: row.status.symbol)
                        }
                        .foregroundStyle(row.status == .missed ? Color.secondary : Theme.mint)
                        Spacer()
                        Text("Edit").font(.callout)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// Start, resume or reopen today's logged workout for a gym day.
    @ViewBuilder
    private func workoutRow(_ day: PlanDay) -> some View {
        let workouts = model.workouts
        if let active = workouts.active(), active.planDayId == day.dayId {
            Button { openWorkout = active } label: {
                Label("Resume workout", systemImage: "play.fill").frame(maxWidth: .infinity).padding(.vertical, 4)
            }
            .buttonStyle(GradientButtonStyle())
        } else if let done = workouts.finished().first(where: {
            $0.planDayId == day.dayId && model.calendar.isDate($0.startedAt, inSameDayAs: .now)
        }) {
            Button { openWorkout = done } label: {
                HStack {
                    Label("Workout logged · sets: \(WorkoutLog.doneHardSets(workouts.record(of: done)).text)", systemImage: "checkmark.seal.fill")
                        .foregroundStyle(Theme.mint)
                    Spacer()
                    Image(systemName: "chevron.forward").font(.footnote).foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
        } else {
            Button {
                openWorkout = model.startWorkout(from: day, title: TrainingText.title(of: day, library: model.exercises))
            } label: {
                Label("Start workout", systemImage: "play.fill").frame(maxWidth: .infinity).padding(.vertical, 4)
            }
            .buttonStyle(GradientButtonStyle())
        }
    }

    @ViewBuilder
    private func checkInRow(_ day: PlanDay, checkIn: SessionCheckIn?, primary: Bool) -> some View {
        if let checkIn {
            Button { checkInDay = day } label: {
                HStack {
                    Label { Text(checkIn.status.title) } icon: { Image(systemName: checkIn.status.symbol) }
                        .foregroundStyle(checkIn.status == .missed ? Color.secondary : Theme.mint)
                    if let effort = checkIn.effort {
                        Text("Effort \(effort.text)/\(10.text)").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("Edit").font(.callout)
                }
            }
            .buttonStyle(.plain)
        } else {
            if primary {
                Button { checkInDay = day } label: {
                    Label("Check in", systemImage: "checkmark.circle").frame(maxWidth: .infinity).padding(.vertical, 4)
                }
                .buttonStyle(GradientButtonStyle())
            } else {
                Button { checkInDay = day } label: {
                    Text("Check in without logging").font(.callout).frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
            }
        }
    }

    /// The first training day after today, wrapping into next week.
    private func nextSession() -> PlanDay? {
        let todayNumber = model.calendar.component(.weekday, from: .now)
        let training = plan.sortedDays.filter { $0.kind != .rest }
        return (1...7).lazy.compactMap { offset in
            let weekday = (todayNumber - 1 + offset) % 7 + 1
            return training.first { $0.weekday == weekday }
        }.first
    }
}

/// A plan day in one block: title, what it trains, how long.
struct PlanDaySummary: View {
    @Environment(AppModel.self) private var model
    var day: PlanDay

    var body: some View {
        let library = model.exercises
        let draft = model.training.draft(of: day)
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: day.kind.symbol).font(.title2).foregroundStyle(Theme.mint).frame(width: 34)
            VStack(alignment: .leading, spacing: 4) {
                Text(TrainingText.title(of: day, library: library)).font(.title3.weight(.semibold))
                switch day.kind {
                case .gym:
                    let focus = TrainingText.focus(of: draft, catalog: library.catalog).filter(\.isMajor).prefix(3)
                    if !focus.isEmpty {
                        Text(focus.map { String(localized: $0.title) }.formatted(.list(type: .and).locale(L10n.locale)))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Text("\(day.sortedItems.count.text) exercises · about \(WeeklyVolume.minutes(of: draft).text) min")
                        .font(.caption).foregroundStyle(.secondary)
                case .class:
                    if let c = library.gymClass(id: day.classId) {
                        Text(c.intensity.title).font(.callout).foregroundStyle(c.intensity.tint)
                    }
                case .cardio:
                    if let minutes = day.cardioMinutes { Text("\(minutes.text) min").font(.callout) }
                case .rest:
                    EmptyView()
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.forward").font(.footnote).foregroundStyle(.tertiary)
        }
        .contentShape(.rect)
    }
}

/// The week at a glance: one dot per weekday, today highlighted.
struct WeekStrip: View {
    @Environment(AppModel.self) private var model
    var plan: TrainingPlan

    var body: some View {
        let _ = model.revision
        let today = model.calendar.component(.weekday, from: .now)
        let days = plan.sortedDays
        let statuses = weekStatuses()
        let weeks = model.attendance()
        GlassCard(padding: 14) {
            HStack {
                Text("This week").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                if let current = weeks.last, current.planned > 0 {
                    Text("Sessions: \(current.score.formatted(.number.precision(.fractionLength(0...1)).locale(L10n.locale))) of \(current.planned.text)")
                        .font(.caption).foregroundStyle(current.verdict == .slipping ? Theme.amber : Theme.mint)
                }
            }
            HStack(spacing: 4) {
                ForEach(TrainingText.orderedWeekdays, id: \.self) { weekday in
                    let kinds = days.filter { $0.weekday == weekday && $0.kind != .rest }.map(\.kind)
                    VStack(spacing: 6) {
                        Text(TrainingText.weekdayName(weekday, short: true))
                            .font(.caption2.weight(weekday == today ? .bold : .regular))
                            .foregroundStyle(weekday == today ? Theme.mint : .secondary)
                        ZStack {
                            Circle()
                                .fill(kinds.isEmpty ? AnyShapeStyle(.white.opacity(0.06)) : AnyShapeStyle(Theme.buttonGradient))
                            Image(systemName: kinds.first?.symbol ?? "moon.zzz")
                                .font(.caption)
                                .foregroundStyle(kinds.isEmpty ? Color.secondary : Color.white)
                        }
                        .frame(width: 34, height: 34)
                        .overlay {
                            if weekday == today { Circle().stroke(Theme.mint, lineWidth: 2).padding(-3) }
                        }
                        .overlay(alignment: .bottomTrailing) {
                            if let status = statuses[weekday] {
                                Image(systemName: status.symbol)
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(status == .missed ? Color.secondary : Theme.mint)
                                    .background(Circle().fill(.background).padding(-1))
                                    .offset(x: 4, y: 4)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text("\(TrainingText.weekdayName(weekday)): \(kinds.first.map { String(localized: $0.title) } ?? String(localized: "Rest"))"))
                    .accessibilityValue(statuses[weekday].map { Text($0.title) } ?? Text(verbatim: ""))
                }
            }
            let past = weeks.dropLast().filter { $0.planned > 0 }
            if !past.isEmpty {
                let done = past.map(\.score).reduce(0, +)
                let planned = past.map(\.planned).reduce(0, +)
                Text("Previous weeks: \(done.formatted(.number.precision(.fractionLength(0...1)).locale(L10n.locale))) of \(planned.text) sessions")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// The best status checked in on each weekday of the current week.
    private func weekStatuses() -> [Int: CheckInStatus] {
        guard let week = model.calendar.dateInterval(of: .weekOfYear, for: .now) else { return [:] }
        var result: [Int: CheckInStatus] = [:]
        let rank: [CheckInStatus: Int] = [.missed: 0, .partial: 1, .done: 2]
        for row in model.training.checkIns(from: week.start, to: week.end) {
            let weekday = model.calendar.component(.weekday, from: row.date)
            if let old = result[weekday], rank[old, default: 0] >= rank[row.status, default: 0] { continue }
            result[weekday] = row.status
        }
        return result
    }
}
