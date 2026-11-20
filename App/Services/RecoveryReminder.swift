import Foundation
import UserNotifications

/// The post-workout recovery notification (SPEC §19.4): local only, at most one a day, a few minutes
/// after a workout is recorded (a check-in or a new Health workout). Overload warnings for tomorrow ride along.
@MainActor
enum RecoveryReminder {
    static let identifier = "recovery-after-workout"
    static let lastDayKey = "recoveryReminderLastDay"
    static let delay: TimeInterval = 20 * 60

    static func notifyIfNeeded(advice: [RecoveryAdvice], now: Date = .now,
                               defaults: UserDefaults = .standard) async {
        guard let post = advice.first(where: { if case .postWorkout = $0 { true } else { false } }) else { return }
        let day = dayKey(now)
        guard defaults.string(forKey: lastDayKey) != day else { return }

        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .authorized else { return }

        let content = UNMutableNotificationContent()
        content.title = post.title
        var lines = [post.text]
        for item in advice {
            if case .sameMuscleNoRest = item { lines.append(item.text) }
            if case .highSorenessRepeat = item { lines.append(item.text) }
        }
        content.body = lines.joined(separator: "\n")
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
        do {
            try await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
            defaults.set(day, forKey: lastDayKey)
        } catch {}
    }

    /// The day as a Gregorian "yyyy-MM-dd" in the current time zone, whatever calendar the region uses.
    private static func dayKey(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
