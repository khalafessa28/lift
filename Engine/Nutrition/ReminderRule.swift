import Foundation

/// When the evening reminder should fire — SPEC §12b. Calories, protein, carbs and fat count alike.
enum ReminderRule {
    /// A value is still open when at least this share of its target is left…
    static let openShare = 0.2
    /// …and at least this much of it (kcal, g), so a trace of a small target doesn't count.
    static let openMinimum = Macros(kcal: 200, protein: 15, carbs: 15, fat: 10)

    /// Whether any of the four values is still well open.
    static func hasGap(remaining: Macros, target: Macros) -> Bool {
        [(remaining.kcal, target.kcal, openMinimum.kcal),
         (remaining.protein, target.protein, openMinimum.protein),
         (remaining.carbs, target.carbs, openMinimum.carbs),
         (remaining.fat, target.fat, openMinimum.fat)]
            .contains { left, goal, minimum in left >= max(minimum, openShare * goal) }
    }

    /// Today at `hour`:00 if enabled, a value is still open and that time is still ahead; else nil.
    static func fireDate(enabled: Bool, hour: Int, remaining: Macros?, target: Macros?, now: Date,
                         calendar: Calendar = .current) -> Date? {
        guard enabled, let remaining, let target, hasGap(remaining: remaining, target: target),
              let fire = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: now),
              fire > now else { return nil }
        return fire
    }
}
