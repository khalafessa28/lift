import Foundation
import WatchConnectivity

/// Sends the watch its plan over WatchConnectivity (SPEC phase 2W #1): device to device, no internet.
/// Only the latest plan matters, so it goes as the application context, which the system delivers when
/// the watch is reachable and replaces with any newer one.
@MainActor
final class WatchSync: NSObject {
    private(set) var isStarted = false
    /// Called with every workout the watch sends (SPEC phase 2W #5).
    var onWorkout: ((WatchWorkoutPayload) -> Void)?
    private var pending: Data?
    private var lastSent: Data?

    /// Activates the session; call once at launch (not in tests).
    func start() {
        guard !isStarted, WCSession.isSupported() else { return }
        isStarted = true
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func send(_ plan: WatchPlan) {
        guard isStarted, let data = try? plan.encoded() else { return }
        pending = data
        flush()
    }

    private func flush() {
        let session = WCSession.default
        guard let data = pending, session.activationState == .activated, session.isPaired,
              session.isWatchAppInstalled else { return }
        // Same plan as last time apart from its time stamp: nothing to send.
        if let lastSent, Self.sameContent(lastSent, data) { pending = nil; return }
        do {
            try session.updateApplicationContext([WatchPlan.contextKey: data])
            lastSent = data
            pending = nil
        } catch {
            // Kept in `pending`; the next change or the watch coming back tries again.
        }
    }

    private static func sameContent(_ a: Data, _ b: Data) -> Bool {
        guard var x = WatchPlan.decode(a), var y = WatchPlan.decode(b) else { return false }
        x.createdAt = .distantPast
        y.createdAt = .distantPast
        // Days start at midnight, so a plan made on another day still differs.
        return x == y
    }
}

extension WatchSync: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: (any Error)?) {
        Task { @MainActor in self.flush() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    /// The owner switched to another watch: activate again for the new one.
    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    /// A workout finished on the watch. User info is queued by the system and survives the phone being
    /// away or the app closed, so nothing is lost; duplicates are dropped by the payload's id.
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let data = userInfo[WatchWorkoutPayload.userInfoKey] as? Data,
              let payload = WatchWorkoutPayload.decode(data) else { return }
        Task { @MainActor in self.onWorkout?(payload) }
    }

    /// Paired or installed the watch app: send what is waiting.
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in
            self.lastSent = nil
            self.flush()
        }
    }
}
