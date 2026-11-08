import Foundation
import UserNotifications

/// The single local evening reminder (SPEC §12). Local notifications only — nothing leaves the device.
@MainActor
enum ProteinReminder {
    static let identifier = "protein-gap-today"

    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Replaces today's reminder: scheduled only while a protein gap remains, removed once it closes.
    static func refresh(enabled: Bool, hour: Int, proteinRemaining: Double?, suggestionNames: [String],
                        now: Date = .now, calendar: Calendar = .current) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        guard let fire = ReminderRule.fireDate(enabled: enabled, hour: hour, proteinRemaining: proteinRemaining,
                                               now: now, calendar: calendar),
              let remaining = proteinRemaining else { return }

        let grams = Int(remaining.rounded()).formatted()
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Protein still to go")
        let names = suggestionNames.prefix(2)
        if names.count == 2 {
            content.body = String(localized: "\(grams) g of protein left today. Try \(names[names.startIndex]) or \(names[names.startIndex + 1]).")
        } else {
            content.body = String(localized: "\(grams) g of protein left today.")
        }
        content.sound = .default

        // A plain interval avoids any calendar mismatch (Hijri vs Gregorian components).
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, fire.timeIntervalSince(now)), repeats: false)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        try? await center.add(request)
    }
}
