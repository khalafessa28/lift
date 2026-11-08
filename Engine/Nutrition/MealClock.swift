import Foundation

/// The owner's daily meal structure — SPEC §12. Default: two meals, morning and maghrib.
struct MealPattern: Equatable, Hashable, Sendable {
    var mealsPerDay: Int = 2
    /// Usual time of the morning meal (two-meal pattern).
    var morningHour: Int = 10
    /// Usual time of the maghrib meal (two-meal pattern).
    var eveningHour: Int = 18

    static let twoMeals = MealPattern()
    static let threeMeals = MealPattern(mealsPerDay: 3, morningHour: 8, eveningHour: 19)

    var isTwoMeals: Bool { mealsPerDay < 3 }

    /// Main meals, in order. Two meals use the breakfast and dinner slots.
    var mainSlots: [MealSlot] { isTwoMeals ? [.breakfast, .dinner] : [.breakfast, .lunch, .dinner] }

    /// Slots offered in pickers.
    var visibleSlots: [MealSlot] { mainSlots + [.snack] }

    /// A main meal is "still to come" until this hour.
    func closingHour(_ slot: MealSlot) -> Int {
        if isTwoMeals {
            switch slot {
            case .breakfast: return min(max(eveningHour - 1, morningHour + 1), morningHour + 5)
            case .dinner: return 24
            default: return 0
            }
        }
        switch slot {
        case .breakfast: return 11
        case .lunch: return 16
        case .dinner: return 22
        case .snack: return 0
        }
    }
}

/// Which meal comes next and how many main meals are still to come today.
enum MealClock {
    static func mealsLeft(loggedSlots: Set<MealSlot>, now: Date, pattern: MealPattern = .threeMeals,
                          calendar: Calendar = .current) -> [MealSlot] {
        let hour = calendar.component(.hour, from: now)
        // In the two-meal pattern a meal logged in any main slot counts toward the day.
        let loggedMain = loggedSlots.subtracting([.snack]).count
        var left = pattern.mainSlots.filter { !loggedSlots.contains($0) && hour < pattern.closingHour($0) }
        let stillAllowed = max(0, pattern.mealsPerDay - loggedMain)
        if left.count > stillAllowed { left = Array(left.suffix(stillAllowed)) }
        return left
    }

    /// The slot a suggestion is for right now: the next open main meal, else a snack.
    static func currentSlot(loggedSlots: Set<MealSlot>, now: Date, pattern: MealPattern = .threeMeals,
                            calendar: Calendar = .current) -> MealSlot {
        mealsLeft(loggedSlots: loggedSlots, now: now, pattern: pattern, calendar: calendar).first ?? .snack
    }
}

/// Whether a day's log is complete enough to count in the energy balance — SPEC §15.2.
enum DayCompleteness {
    static func isComplete(loggedSlots: Set<MealSlot>, pattern: MealPattern, hasDayTotal: Bool,
                           override: Bool?) -> Bool {
        if let override { return override }
        if hasDayTotal { return true }
        return loggedSlots.subtracting([.snack]).count >= pattern.mealsPerDay
    }
}
