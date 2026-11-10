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

    init(container: ModelContainer, library: FoodLibrary) {
        self.container = container
        self.library = library
        let repo = NutritionRepository(context: container.mainContext)
        self.snapshot = DailyCoach(repository: repo, library: library).snapshot()
    }

    var context: ModelContext { container.mainContext }
    var repository: NutritionRepository { NutritionRepository(context: context, calendar: calendar) }
    var coach: DailyCoach { DailyCoach(repository: repository, library: library) }
    var profile: UserProfile { repository.profile() }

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
            workoutsToday = (try? await health.workouts(on: now, calendar: calendar)) ?? []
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
    }

    func recompute(now: Date = .now) {
        snapshot = coach.snapshot(now: now, stepsToday: stepsToday, dailySteps: dailySteps, dailyActive: activeEnergyByDay)
        revision += 1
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
        await ProteinReminder.refresh(enabled: p.reminderEnabled, hour: p.reminderHour,
                                      proteinRemaining: snapshot.status?.remaining.protein,
                                      suggestionNames: names, now: now, calendar: calendar)
    }

    // MARK: Actions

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
        if enabled, !(await ProteinReminder.requestPermission()) {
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
