import Foundation
import SwiftData
import SwiftUI

/// App-wide state: the database, Health, and the coach's current view of today.
/// Every mutation goes through here so the snapshot, Health and the reminder stay in step.
@MainActor
@Observable
final class AppModel {
    let container: ModelContainer
    let library: FoodLibrary
    /// Bundled exercises and class types (SPEC §2, §19).
    let exercises: ExerciseLibrary
    let health = HealthService()
    var calendar = Calendar.current

    private(set) var snapshot: CoachSnapshot
    private(set) var stepsToday: Int?
    private(set) var dailySteps: [Date: Int] = [:]
    /// From Health (SPEC §16): active energy per day, today's workouts, last night's sleep,
    /// and what other apps logged as food today.
    private(set) var activeEnergyByDay: [Date: Double] = [:]
    private(set) var workoutsToday: [HealthWorkout] = []
    private(set) var sleepLastNight: TimeInterval?
    private(set) var otherAppsToday: Macros?
    /// Bumped on every change so views that fetch on their own can reload.
    private(set) var revision = 0
    var lastError: String?

    init(container: ModelContainer, library: FoodLibrary, exercises: ExerciseLibrary = .empty) {
        self.container = container
        self.library = library
        self.exercises = exercises
        let repo = NutritionRepository(context: container.mainContext)
        self.snapshot = DailyCoach(repository: repo, library: library).snapshot()
    }

    var context: ModelContext { container.mainContext }
    var repository: NutritionRepository { NutritionRepository(context: context, calendar: calendar) }
    var coach: DailyCoach {
        let plan = training.activePlan()
        let weekdays = Set((plan?.sortedDays ?? []).filter { $0.kind != .rest }.map(\.weekday))
        return DailyCoach(repository: repository, library: library, dailySteps: dailySteps, dailyActive: activeEnergyByDay,
                          trainingWeekdays: weekdays, trainedToday: trainedToday())
    }
    var profile: UserProfile { repository.profile() }
    var training: TrainingRepository { TrainingRepository(context: context, calendar: calendar) }
    var workouts: WorkoutRepository { WorkoutRepository(context: context, calendar: calendar) }
    /// The rest timer between sets (SPEC §4, phase 2).
    let restTimer = RestTimer()
    /// Sends today's session and the coming days to the watch (SPEC phase 2W #1).
    let watchSync = WatchSync()
    private var watchPush: Task<Void, Never>?

    // MARK: Workouts (SPEC §3, phase 2 #1)

    /// Starts logging a plan day. Asks once for notifications so the rest timer can ring in the background.
    @discardableResult
    func startWorkout(from day: PlanDay, title: String, now: Date = .now) -> Workout {
        let workout = workouts.start(from: day, title: title, catalog: exercises.catalog, now: now)
        workoutDidChange()
        Task { _ = await EveningReminder.requestPermission() }
        return workout
    }

    /// Saves set edits without recomputing the nutrition snapshot.
    func workoutDidChange() {
        save()
        revision += 1
        scheduleWatchPush()
    }

    // MARK: Watch (SPEC phase 2W)

    /// What the watch is sent: the coming days of the plan with the sets a workout started now would get.
    func watchPlan(now: Date = .now) -> WatchPlan {
        let library = exercises
        return WatchPlanBuilder(training: training, workouts: workouts, catalog: library.catalog,
                                title: { TrainingText.title(of: $0, library: library) },
                                name: { TrainingText.exerciseName($0, library: library) },
                                unit: profile.weightUnit, barKg: training.profile().barWeightKg,
                                plates: training.profile().plates, calendar: calendar)
            .plan(now: now)
    }

    /// Starts talking to the watch: plans go out, finished workouts come in.
    func startWatchSync() {
        watchSync.onWorkout = { [weak self] payload in self?.receiveWatchWorkout(payload) }
        watchSync.start()
    }

    /// Stores a workout finished on the watch once (SPEC phase 2W #5); the watch already saved it to Health.
    func receiveWatchWorkout(_ payload: WatchWorkoutPayload) {
        guard workouts.importFromWatch(payload, training: training) != nil else { return }
        didChange()
        Task { await refreshRecoveryReminder() }
    }

    /// Sends the watch a fresh plan a moment after the last change, so a burst of edits goes once. The same
    /// plan feeds the iPhone's "Today's workout" widget through the app group (phase 3 #3).
    func scheduleWatchPush() {
        watchPush?.cancel()
        watchPush = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, let self else { return }
            let plan = self.watchPlan()
            if self.watchSync.isStarted { self.watchSync.send(plan) }
            TodayWidget.update(plan)
        }
    }

    /// The session and the set that follows `set`, for the rest Live Activity (phase 3 #2). The order is the
    /// watch's: drop sets right away, supersets round by round (`WorkoutCursor`).
    func restInfo(after set: WorkoutSet) -> RestTimer.Info? {
        guard let entry = set.entry, let workout = entry.workout else { return nil }
        let title = workout.title.isEmpty ? String(localized: "Workout") : workout.title
        guard let e = workout.sortedEntries.firstIndex(where: { $0 === entry }),
              let s = entry.sortedSets.firstIndex(where: { $0 === set }) else { return nil }
        guard let next = NextSet.after(entry: e, set: s, in: workouts.record(of: workout)) else {
            return RestTimer.Info(title: title)
        }
        let unit = profile.weightUnit
        var parts: [String] = []
        if next.kind == .warmup {
            parts.append(String(localized: SetKind.warmup.title))
        } else if let number = next.number {
            parts.append(String(localized: "Set \(number.text) of \(next.count.text)"))
        }
        if let weight = next.weightKg, let reps = next.reps {
            parts.append("\(unit.fromKg(weight).decimals(2)) \(String(localized: unit.title)) × \(reps.text)")
        } else if let reps = next.reps {
            parts.append("× \(reps.text)")
        }
        return RestTimer.Info(title: title, next: TrainingText.exerciseName(next.exerciseId, library: exercises),
                              detail: parts.joined(separator: " · "))
    }

    func finishWorkout(_ workout: Workout, now: Date = .now) {
        workouts.finish(workout, training: training, now: now)
        restTimer.stop()
        didChange()
        Task {
            await saveToHealth(workout)
            await refreshRecoveryReminder()
        }
    }

    /// Writes a finished workout to Health once, when Health is on (SPEC phase 2 #6).
    private func saveToHealth(_ workout: Workout) async {
        guard profile.healthEnabled, health.isAvailable, let span = HealthSync.workoutToSave(workout) else { return }
        // Like weigh-ins: a refused write permission is the owner's choice, not an error to show.
        guard let id = try? await health.saveStrengthWorkout(start: span.start, end: span.end) else { return }
        workout.healthWorkoutId = id
        save()
    }

    func deleteWorkout(_ workout: Workout) {
        if !workout.isFinished { restTimer.stop() }
        workouts.delete(workout)
        didChange()
    }

    // MARK: Training (SPEC §19)

    /// The owner's training limits, for the plan checker.
    var trainingLimits: TrainingLimits {
        let p = training.profile()
        return TrainingLimits(daysPerWeek: p.daysPerWeek, experience: p.experience, sessionMinutes: p.sessionMinutes)
    }

    /// The coach's conversation (SPEC §19.3) — kept for this session only, never saved.
    let coachChat = CoachChatModel()

    /// The coach uses the same provider and model as meal logging, once the owner turned it on.
    var coachAI: (any CoachAI)? {
        _ = aiKeyRevision
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-fakeCoach") { return FakeCoachAI() }
        #endif
        guard training.profile().coachAIEnabled else { return nil }
        let m = profile.aiModel
        guard let key = APIKeyStore.read(m.provider), !key.isEmpty else { return nil }
        switch m.provider {
        case .anthropic: return ClaudeCoachAI(client: AnthropicClient(apiKey: key), model: m)
        case .gemini: return GeminiCoachAI(client: GeminiClient(apiKey: key), model: m)
        }
    }

    /// Some provider has a key, so the coach could be turned on.
    var coachAIPossible: Bool { hasAIKey(profile.aiProvider) }

    /// Saves the plan intake form's answers (SPEC §19.1); from now on the coach treats them as known.
    func saveTrainingIntake(goal: TrainingGoal, modality: TrainingModality, days: Int, weekdays: [Int],
                            experience: TrainingExperience, minutes: Int, limitations: String) {
        let p = training.profile()
        p.goal = goal
        p.modality = modality
        p.daysPerWeek = days
        p.preferredWeekdays = weekdays
        p.experience = experience
        p.sessionMinutes = minutes
        p.limitations = limitations
        p.intakeAt = .now
        save()
        revision += 1
    }

    func setCoachAI(_ on: Bool) {
        training.profile().coachAIEnabled = on
        aiKeyRevision += 1
        save()
    }

    /// What the coach may know right now.
    func coachContext(now: Date = .now) -> CoachContext {
        CoachContextBuilder(nutrition: repository, training: training, library: exercises, calendar: calendar)
            .context(now: now, languageCode: L10n.languageCode)
    }

    /// Saves a plan as the active one and records the change.
    @discardableResult
    func usePlan(_ draft: PlanDraft) -> TrainingPlan {
        let plan = training.save(draft)
        didChange()
        return plan
    }

    /// Puts another exercise in this slot of the plan; sets, reps and rest stay (SPEC §4, 1B #3).
    /// The note was written for the old exercise, so it goes.
    func swapExercise(_ item: PlanExercise, to exerciseId: String) {
        guard item.exerciseId != exerciseId else { return }
        item.exerciseId = exerciseId
        item.note = ""
        didChange()
    }

    func updatePrescription(_ item: PlanExercise, sets: Int, repsMin: Int, reps: Int, restSeconds: Int) {
        training.update(item, sets: sets, repsMin: repsMin, reps: reps, restSeconds: restSeconds)
        didChange()
    }

    /// Adds an exercise to a gym day with the starter sets, reps and rest for the owner's experience.
    func addExercise(_ exerciseId: String, to day: PlanDay) {
        let compound = exercises.exercise(id: exerciseId)?.isCompound ?? true
        let p = StarterPlans.prescription(compound: compound, experience: training.profile().experience)
        training.add(exerciseId, to: day, sets: p.sets, repsMin: p.repsMin, reps: p.reps, restSeconds: p.rest)
        didChange()
    }

    func toggleSuperset(_ item: PlanExercise) {
        training.toggleSuperset(item)
        didChange()
    }

    func removeExercise(_ item: PlanExercise) {
        training.remove(item)
        didChange()
    }

    func moveExercises(in day: PlanDay, from source: IndexSet, to destination: Int) {
        training.moveItems(in: day, from: source, to: destination)
        didChange()
    }

    /// Moves a day to another weekday (swapping with what is there); tomorrow's recovery advice may change.
    func moveDay(_ day: PlanDay, to weekday: Int) {
        training.move(day, to: weekday)
        didChange()
        Task { await refreshRecoveryReminder() }
    }

    // MARK: AI meal capture (SPEC §18)

    /// Bumped when an API key changes, so views re-read `aiReady`.
    private(set) var aiKeyRevision = 0

    /// The AI is on and the provider used for logging has a key.
    var aiReady: Bool {
        profile.aiEnabled && hasAIKey(profile.aiProvider)
    }

    func hasAIKey(_ provider: AIProvider) -> Bool {
        _ = aiKeyRevision
        return APIKeyStore.hasKey(provider)
    }

    /// Models whose provider has a key, for the comparison screen.
    var aiModelsWithKeys: [AIModel] {
        AIModel.allCases.filter { hasAIKey($0.provider) }
    }

    /// The reader used when logging.
    var mealAI: (any MealAI)? {
        aiReady ? mealAI(for: profile.aiModel) : nil
    }

    /// A reader for any model whose provider has a key.
    func mealAI(for model: AIModel) -> (any MealAI)? {
        guard let key = APIKeyStore.read(model.provider), !key.isEmpty else { return nil }
        switch model.provider {
        case .anthropic:
            return ClaudeMealAI(client: AnthropicClient(apiKey: key), model: model, webSearch: profile.aiWebSearch)
        case .gemini:
            return GeminiMealAI(client: GeminiClient(apiKey: key), model: model, webSearch: profile.aiWebSearch)
        }
    }

    /// The owner's foods, offered to the AI so it reuses their values.
    func aiOwnFoods() -> [AIOwnFood] {
        repository.customFoods().map { food in
            AIOwnFood(ref: food.ref, name: L10n.name(en: food.nameEn, ar: food.nameAr),
                      servingName: food.servingName, servingGrams: food.servingGrams,
                      per100g: food.macros * (100 / max(1, food.servingGrams)))
        }
    }

    /// Saves (or, when empty, removes) a provider's key. A new key turns the assistant on; when the
    /// provider used for logging loses its key, the other one takes over if it has a key.
    func setAPIKey(_ key: String, for provider: AIProvider) {
        APIKeyStore.save(key, for: provider)
        if APIKeyStore.hasKey(provider) {
            if !profile.aiEnabled || !APIKeyStore.hasKey(profile.aiProvider) { profile.aiProvider = provider }
            profile.aiEnabled = true
        } else if profile.aiProvider == provider {
            if let other = AIProvider.allCases.first(where: APIKeyStore.hasKey) {
                profile.aiProvider = other
            } else {
                profile.aiEnabled = false
            }
        }
        aiKeyRevision += 1
        save()
    }

    // MARK: Attendance & recovery (SPEC §19.4)

    /// Trained today: a done or partial check-in, or any workout in Health.
    func trainedToday(now: Date = .now) -> Bool {
        !workoutsToday.isEmpty || training.checkIns(on: now).contains { $0.status != .missed }
    }

    /// Advice for today, offline, in the order of SPEC §19.4.
    func recoveryAdvice(now: Date = .now) -> [RecoveryAdvice] {
        let repo = training
        let missed = Set(repo.checkIns(on: now).filter { $0.status == .missed }.compactMap(\.planDayId))
        let today = repo.planDays(on: now).filter { $0.kind != .rest && !missed.contains($0.dayId) }.map(repo.draft(of:))
        let tomorrowDate = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        let tomorrow = repo.planDays(on: tomorrowDate).filter { $0.kind != .rest }.map(repo.draft(of:))
        let since = calendar.date(byAdding: .day, value: -14, to: calendar.startOfDay(for: now)) ?? now
        let recent = repo.checkIns(from: since, to: .distantFuture).map(repo.record(of:))
        let input = RecoveryInput(today: today, tomorrow: tomorrow, trainedToday: trainedToday(now: now),
                                  sleepLastNight: sleepLastNight, proteinLeft: snapshot.status?.remaining.protein,
                                  checkIns: recent)
        return RecoveryAdvisor.advice(input, catalog: exercises.catalog)
    }

    /// This week and the four before it, oldest first; empty without an active plan.
    func attendance(now: Date = .now) -> [WeekAttendance] {
        let repo = training
        guard let plan = repo.activePlan() else { return [] }
        var sessions: [Int: Int] = [:]
        for day in plan.sortedDays where day.kind != .rest { sessions[day.weekday, default: 0] += 1 }
        return TrainingAttendance.weeks(sessionsByWeekday: sessions, checkIns: repo.allCheckIns().map(repo.record(of:)),
                                        since: plan.createdAt, now: now, count: 5, calendar: calendar)
    }

    func saveCheckIn(_ record: CheckInRecord) {
        training.checkIn(record)
        save()
        revision += 1
        Task {
            if record.status != .missed { _ = await EveningReminder.requestPermission() }
            await refreshRecoveryReminder()
        }
    }

    func deleteCheckIn(_ row: SessionCheckIn) {
        training.delete(row)
        save()
        revision += 1
    }

    /// The post-workout notification: at most one a day, only once a workout is recorded.
    func refreshRecoveryReminder(now: Date = .now) async {
        await RecoveryReminder.notifyIfNeeded(advice: recoveryAdvice(now: now), now: now)
    }

    // MARK: Refresh

    /// Pulls steps and weigh-ins from Health (if enabled), then recomputes today.
    func refresh(now: Date = .now) async {
        if profile.healthEnabled, health.isAvailable {
            if profile.healthPermissionsVersion < HealthService.permissionsVersion {
                try? await health.requestAuthorization()
                profile.healthPermissionsVersion = HealthService.permissionsVersion
                save()
            }
            stepsToday = try? await health.steps(on: now, calendar: calendar)
            dailySteps = (try? await health.dailySteps(days: 60, endingOn: now, calendar: calendar)) ?? [:]
            activeEnergyByDay = (try? await health.dailyActiveEnergy(days: 60, endingOn: now, calendar: calendar)) ?? [:]
            // This app's own workouts are already in the log (and linked to their check-in).
            workoutsToday = ((try? await health.workouts(on: now, calendar: calendar)) ?? []).filter { !$0.writtenByThisApp }
            sleepLastNight = try? await health.sleepLastNight(now: now)
            otherAppsToday = try? await health.dietaryFromOtherApps(on: now, calendar: calendar)
            if let since = calendar.date(byAdding: .day, value: -90, to: now),
               let samples = try? await health.bodyMass(since: since),
               HealthSync.importWeights(samples, into: repository) > 0 {
                save()
            }
        }
        recompute(now: now)
        await refreshReminder(now: now)
        await refreshRecoveryReminder(now: now)
    }

    func recompute(now: Date = .now) {
        snapshot = coach.snapshot(now: now, stepsToday: stepsToday)
        revision += 1
        scheduleWatchPush()
    }

    private func save() {
        do { try context.save() } catch { lastError = error.localizedDescription }
    }

    /// Call after any change to the log, foods or profile.
    func didChange() {
        save()
        recompute()
        Task { await refreshReminder() }
    }

    func refreshReminder(now: Date = .now) async {
        let p = profile
        let names = snapshot.suggestions.prefix(2).map { L10n.name(en: $0.titleEn, ar: $0.titleAr) }
        await EveningReminder.refresh(enabled: p.reminderEnabled, hour: p.reminderHour,
                                      remaining: snapshot.status?.remaining, target: snapshot.targets?.macros,
                                      suggestionNames: names, now: now, calendar: calendar)
    }

    // MARK: Actions

    // MARK: Chat (SPEC §14) — kept for this session only, never saved

    private(set) var chat: [ChatLine] = []

    /// What a typed or spoken request asks for. A plain food description ("2 eggs and laban") counts as
    /// logging a meal, so the home bar works as a quick add.
    func intent(for text: String) -> AssistantIntent {
        let intent = IntentParser.parse(text)
        guard intent == .unknown else { return intent }
        let matcher = MealMatcher(library: library, extra: repository.customFoods().map(MealDraftBuilder.matchable))
        return matcher.match(text).items.isEmpty ? .unknown : .logMeal
    }

    /// Answers a chat message: the reply, and the screen it points to as a button under it.
    func ask(_ text: String) {
        let reply = AssistantReply.make(for: intent(for: text), snapshot: snapshot, unit: profile.weightUnit)
        var line = ChatLine(fromOwner: false, text: reply.text)
        switch reply.action {
        case .none: break
        case .logWeight(let kg): Task { await logWeight(kg: kg) }
        case .open(.logMeal):
            line.action = reply.action
            line.mealText = text
        default: line.action = reply.action
        }
        chat.append(ChatLine(fromOwner: true, text: text))
        chat.append(line)
    }

    func clearChat() { chat = [] }

    /// Foods an on-device meal idea may combine: the rule-based suggestions, a longer list (phase 2 #12).
    func mealIdeaCandidates() -> [SuggestionItem] {
        guard let status = snapshot.status else { return [] }
        var coach = self.coach
        coach.suggestionLimit = 12
        return coach.suggestions(remaining: status.remaining, slot: snapshot.slot, mealsLeft: max(1, snapshot.mealsLeft),
                                 weightKg: snapshot.weightKg, targetKcal: snapshot.targets?.macros.kcal)
    }

    func log(_ suggestion: SuggestionItem, slot: MealSlot? = nil) {
        coach.log(suggestion, slot: slot ?? snapshot.slot)
        didChange()
    }

    func logWeight(kg: Double, waistCm: Double? = nil, date: Date = .now) async {
        let weight = repository.logWeight(kg: kg, date: date)
        if let waistCm { repository.logWaist(cm: waistCm, date: date) }
        if profile.healthEnabled, health.isAvailable {
            weight.healthSampleId = try? await health.saveBodyMass(kg: kg, date: date)
        }
        didChange()
    }

    func connectHealth() async {
        do {
            try await health.requestAuthorization()
            profile.healthEnabled = true
            profile.healthPermissionsVersion = HealthService.permissionsVersion
            save()
        } catch {
            lastError = error.localizedDescription
        }
        await refresh()
    }

    func setReminder(enabled: Bool) async {
        if enabled, !(await EveningReminder.requestPermission()) {
            profile.reminderEnabled = false
        } else {
            profile.reminderEnabled = enabled
        }
        save()
        await refreshReminder()
    }

    /// Logs what other apps saved to Health today as one quick entry, so nothing is counted twice.
    func importOtherAppsToday() {
        guard let m = otherAppsToday, m.kcal > 0 else { return }
        repository.quickAdd(title: String(localized: "From other apps (Health)"), protein: m.protein, carbs: m.carbs,
                            fat: m.fat, kcal: m.kcal, slot: snapshot.slot)
        otherAppsToday = nil
        didChange()
    }

    // MARK: Preferences (SPEC §16)

    func toggleFavorite(_ ref: String) {
        var prefs = profile.preferences
        if prefs.favorites.contains(ref) { prefs.favorites.remove(ref) } else { prefs.favorites.insert(ref) }
        profile.preferences = prefs
        didChange()
    }

    func setDisliked(_ ref: String, _ disliked: Bool) {
        var prefs = profile.preferences
        if disliked { prefs.disliked.insert(ref); prefs.favorites.remove(ref) } else { prefs.disliked.remove(ref) }
        profile.preferences = prefs
        didChange()
    }

    func setAllergen(_ allergen: Allergen, _ avoid: Bool) {
        var prefs = profile.preferences
        if avoid { prefs.allergens.insert(allergen) } else { prefs.allergens.remove(allergen) }
        profile.preferences = prefs
        didChange()
    }

    func delete(_ entry: FoodLogEntry) {
        context.delete(entry)
        didChange()
    }
}
