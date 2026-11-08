import Foundation

/// Which meal comes next and how many main meals are still to come today.
/// Breakfast is "open" until 11:00, lunch until 16:00, dinner until 22:00.
enum MealClock {
    static let closingHour: [MealSlot: Int] = [.breakfast: 11, .lunch: 16, .dinner: 22]
    static let mainMeals: [MealSlot] = [.breakfast, .lunch, .dinner]

    /// Main meals not yet logged whose time has not passed.
    static func mealsLeft(loggedSlots: Set<MealSlot>, now: Date, calendar: Calendar = .current) -> [MealSlot] {
        let hour = calendar.component(.hour, from: now)
        return mainMeals.filter { slot in
            !loggedSlots.contains(slot) && hour < (closingHour[slot] ?? 24)
        }
    }

    /// The slot a suggestion is for right now: the next open main meal, else a snack.
    static func currentSlot(loggedSlots: Set<MealSlot>, now: Date, calendar: Calendar = .current) -> MealSlot {
        mealsLeft(loggedSlots: loggedSlots, now: now, calendar: calendar).first ?? .snack
    }
}
