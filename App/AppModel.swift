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

    /// Bumped when the API key changes, so views re-read `aiReady`.
    private(set) var aiKeyRevision = 0

    /// The AI is on and has a key.
    var aiReady: Bool {
        _ = aiKeyRevision
        return profile.aiEnabled && APIKeyStore.hasKey
    }

    var mealAI: MealAI? {
        guard aiReady, let key = APIKeyStore.read() else { return nil }
        return MealAI(client: AnthropicClient(apiKey: key), model: profile.aiModel, webSearch: profile.aiWebSearch)
    }

    func setAPIKey(_ key: String) {
        APIKeyStore.save(key)
        if APIKeyStore.hasKey, !profile.aiEnabled { profile.aiEnabled = true }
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
