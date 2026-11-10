import Foundation
import UserNotifications

/// The single local evening reminder (SPEC §12b). Local notifications only — nothing leaves the device.
/// It names what's left of all four values alike, never one of them alone.
@MainActor
enum EveningReminder {
    /// Kept from the first version, so a reminder scheduled by it is still replaced.
    static let identifier = "protein-gap-today"

    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Replaces today's reminder: scheduled only while a value is still open, removed once the day is covered.
    static func refresh(enabled: Bool, hour: Int, remaining: Macros?, target: Macros?, suggestionNames: [String],
                        now: Date = .now, calendar: Calendar = .current) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        guard let fire = ReminderRule.fireDate(enabled: enabled, hour: hour, remaining: remaining, target: target,
                                               now: now, calendar: calendar),
              let remaining else { return }

        let content = UNMutableNotificationContent()
        content.title = String(localized: "Today isn't complete yet")
        var body = String(localized: "Left today: \(max(0, remaining.kcal).whole) kcal, protein \(max(0, remaining.protein).whole) g, carbs \(max(0, remaining.carbs).whole) g, fat \(max(0, remaining.fat).whole) g.")
        let names = Array(suggestionNames.prefix(2))
        if names.count == 2 { body += " " + String(localized: "Try \(names[0]) or \(names[1]).") }
        content.body = body
        content.sound = .default

        // A plain interval avoids any calendar mismatch (Hijri vs Gregorian components).
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, fire.timeIntervalSince(now)), repeats: false)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        try? await center.add(request)
    }
}
