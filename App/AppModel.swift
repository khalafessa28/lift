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

    // MARK: Refresh

    /// Pulls steps and weigh-ins from Health (if enabled), then recomputes today.
    func refresh(now: Date = .now) async {
        if profile.healthEnabled, health.isAvailable {
            stepsToday = try? await health.steps(on: now, calendar: calendar)
            dailySteps = (try? await health.dailySteps(days: 60, endingOn: now, calendar: calendar)) ?? [:]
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
        snapshot = coach.snapshot(now: now, stepsToday: stepsToday, dailySteps: dailySteps)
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

    func delete(_ entry: FoodLogEntry) {
        context.delete(entry)
        didChange()
    }
}
