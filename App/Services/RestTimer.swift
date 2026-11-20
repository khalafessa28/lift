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
    private var startedAt: Date?
    /// What the Live Activity shows next to the countdown.
    private var info: Info?

    /// The session and the set after this rest, already in the app's language.
    struct Info: Equatable {
        var title: String
        var next: String?
        var detail: String?
    }

    @ObservationIgnored private lazy var activity = RestActivity()

    var isRunning: Bool { endsAt != nil }

    func remaining(at now: Date = .now) -> Int {
        guard let endsAt else { return 0 }
        return max(0, Int(endsAt.timeIntervalSince(now).rounded(.up)))
    }

    func start(seconds: Int, info: Info? = nil, now: Date = .now) {
        guard seconds > 0 else { stop(); return }
        endsAt = now.addingTimeInterval(TimeInterval(seconds))
        startedAt = now
        total = seconds
        self.info = info
        schedule(now: now)
        showActivity()
    }

    /// Adds or takes off time; at zero or below the timer stops.
    func adjust(by seconds: Int, now: Date = .now) {
        guard let endsAt else { return }
        let next = max(now, endsAt).addingTimeInterval(TimeInterval(seconds))
        guard next > now else { stop(); return }
        self.endsAt = next
        total = max(total + seconds, 1)
        schedule(now: now)
        showActivity()
    }

    func stop() {
        endsAt = nil
        startedAt = nil
        total = 0
        info = nil
        activity.endCurrent()
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.identifier])
    }

    private func showActivity() {
        guard let endsAt, let startedAt, let info else { activity.endCurrent(); return }
        // Keep the progress bar's start before the end after "−15".
        let start = min(startedAt, endsAt.addingTimeInterval(-1))
        activity.show(title: info.title, start: start, end: endsAt, next: info.next, detail: info.detail)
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
