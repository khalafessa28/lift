import Foundation

/// Brings Health body-mass samples into the local log without duplicates.
@MainActor
enum HealthSync {
    /// Returns how many weigh-ins were added.
    @discardableResult
    static func importWeights(_ samples: [HealthWeight], into repo: NutritionRepository) -> Int {
        let known = Set(repo.weights().compactMap(\.healthSampleId))
        var added = 0
        for s in samples where !s.writtenByThisApp && !known.contains(s.id) {
            repo.logWeight(kg: s.kg, date: s.date, source: .health, healthSampleId: s.id)
            added += 1
        }
        return added
    }
}
