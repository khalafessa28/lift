import Foundation
import Observation
import UserNotifications

/// The rest between sets. Counts down to `endsAt`; a local notification rings if the app is in the
/// background when it ends. Local only.
@MainActor
@Observable
final class RestTimer {
    static let identifier = "rest-timer"

    private(set) var endsAt: Date?
    /// Length of the current rest, for the progress ring.
    private(set) var total: Int = 0

    var isRunning: Bool { endsAt != nil }

    func remaining(at now: Date = .now) -> Int {
        guard let endsAt else { return 0 }
        return max(0, Int(endsAt.timeIntervalSince(now).rounded(.up)))
    }

    func start(seconds: Int, now: Date = .now) {
        guard seconds > 0 else { stop(); return }
        endsAt = now.addingTimeInterval(TimeInterval(seconds))
        total = seconds
        schedule(now: now)
    }

    /// Adds or takes off time; at zero or below the timer stops.
    func adjust(by seconds: Int, now: Date = .now) {
        guard let endsAt else { return }
        let next = max(now, endsAt).addingTimeInterval(TimeInterval(seconds))
        guard next > now else { stop(); return }
        self.endsAt = next
        total = max(total + seconds, 1)
        schedule(now: now)
    }

    func stop() {
        endsAt = nil
        total = 0
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.identifier])
    }

    private func schedule(now: Date) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.identifier])
        guard let endsAt else { return }
        let interval = endsAt.timeIntervalSince(now)
        guard interval >= 1 else { return }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Rest is over")
        content.body = String(localized: "Time for the next set.")
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        center.add(UNNotificationRequest(identifier: Self.identifier, content: content, trigger: trigger)) { _ in }
    }
}
