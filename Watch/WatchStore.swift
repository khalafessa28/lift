import Foundation
import Observation
import WatchConnectivity
import WidgetKit

/// The plan the phone sent last (SPEC phase 2W #1), kept on the watch so it works with the phone away.
@MainActor
@Observable
final class WatchStore {
    private static let storageKey = "watchPlan"
    private static let activeKey = "activeWorkout"

    private(set) var plan: WatchPlan?
    /// The workout being logged, kept across launches.
    private(set) var active: ActiveWorkout?
    @ObservationIgnored private var buzzTask: Task<Void, Never>?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var link: PhoneLink?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        plan = defaults.data(forKey: Self.storageKey).flatMap(WatchPlan.decode)
        active = defaults.data(forKey: Self.activeKey).flatMap { try? JSONDecoder().decode(ActiveWorkout.self, from: $0) }
    }

    // MARK: Logging (SPEC phase 2W #2–3)

    func startWorkout(_ session: WatchPlan.Session, now: Date = .now) {
        active = ActiveWorkout(session: session, now: now)
        saveActive()
    }

    func complete(_ position: SetPosition, now: Date = .now) {
        guard var workout = active else { return }
        let records = workout.records(completing: position)
        workout.complete(position, now: now)
        active = workout
        saveActive()
        lastRecords = records
        Haptics.play(records.isEmpty ? .success : .record)
        scheduleBuzzes(now: now)
    }

    /// Records the last ticked set beat (SPEC phase 2W #6); shown until the next set.
    private(set) var lastRecords: [RecordKind] = []

    func update(_ position: SetPosition, weight: Double?, reps: Int?) {
        guard var workout = active else { return }
        workout.update(position, weight: weight, reps: reps)
        active = workout
        saveActive()
    }

    func select(_ position: SetPosition) {
        guard var workout = active else { return }
        lastRecords = []
        workout.position = position
        workout.restEnd = nil
        active = workout
        saveActive()
        buzzTask?.cancel()
    }

    func addSet(to entry: Int, kind: SetKind) {
        guard var workout = active else { return }
        lastRecords = []
        workout.addSet(to: entry, kind: kind)
        active = workout
        saveActive()
        buzzTask?.cancel()
    }

    /// ±15 s on the running rest.
    func adjustRest(by seconds: TimeInterval, now: Date = .now) {
        guard var workout = active, let end = workout.restEnd else { return }
        workout.restEnd = RestClock.adjusted(end: end, by: seconds, now: now)
        active = workout
        saveActive()
        scheduleBuzzes(now: now)
    }

    func skipRest() {
        guard var workout = active else { return }
        workout.restEnd = nil
        active = workout
        saveActive()
        buzzTask?.cancel()
    }

    /// Ends the workout on the watch and queues it for the phone (SPEC phase 2W #5). Returns what was logged.
    @discardableResult
    func finishWorkout(now: Date = .now, healthWorkoutId: String? = nil) -> ActiveWorkout? {
        guard var workout = active else { return nil }
        workout.workout.endedAt = now
        workout.restEnd = nil
        workout.healthWorkoutId = healthWorkoutId
        buzzTask?.cancel()
        active = nil
        defaults.removeObject(forKey: Self.activeKey)
        let payload = WatchWorkoutPayload(id: workout.id, workout: workout.workout, healthWorkoutId: healthWorkoutId)
        if let data = try? payload.encoded() { link?.send(workout: data) }
        lastFinished = workout
        if var plan {
            plan.markLogged(planDayId: workout.workout.planDayId, on: workout.workout.startedAt)
            self.plan = plan
            if let data = try? plan.encoded() {
                defaults.set(data, forKey: Self.storageKey)
                SharedPlan.write(data)
                WidgetCenter.shared.reloadAllTimelines()
            }
        }
        return workout
    }

    /// The workout finished last, for the summary screen.
    private(set) var lastFinished: ActiveWorkout?

    /// Drops the workout without keeping it.
    func discardWorkout() {
        buzzTask?.cancel()
        active = nil
        defaults.removeObject(forKey: Self.activeKey)
    }

    private func saveActive() {
        guard let active, let data = try? JSONEncoder().encode(active) else { return }
        defaults.set(data, forKey: Self.activeKey)
    }

    /// A tap 10 s before the rest ends and a stronger one at the end.
    private func scheduleBuzzes(now: Date) {
        buzzTask?.cancel()
        guard let end = active?.restEnd else { return }
        let moments = RestClock.buzzes(end: end, now: now)
        buzzTask = Task {
            for moment in moments {
                let wait = moment.timeIntervalSinceNow
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                if Task.isCancelled { return }
                Haptics.play(moment == end ? .stop : .click)
            }
        }
    }

    /// Starts listening to the phone.
    func start() {
        #if DEBUG
        if WatchDemo.isOn, let data = try? WatchDemo.plan().encoded() {
            plan = nil
            discardWorkout()
            receive(data)
        }
        #endif
        guard link == nil, WCSession.isSupported() else { return }
        let link = PhoneLink { [weak self] data in self?.receive(data) }
        self.link = link
        link.activate()
    }

    /// Keeps a plan from the phone unless an older one arrives late.
    func receive(_ data: Data) {
        guard let new = WatchPlan.decode(data) else { return }
        if let plan, plan.createdAt > new.createdAt { return }
        plan = new
        defaults.set(data, forKey: Self.storageKey)
        // The watch face card reads its own copy (phase 2W #7).
        SharedPlan.write(data)
        WidgetCenter.shared.reloadAllTimelines()
    }
}

/// The WatchConnectivity side: hands every plan the phone sends to `onPlan`.
final class PhoneLink: NSObject, WCSessionDelegate, Sendable {
    private let onPlan: @MainActor @Sendable (Data) -> Void

    init(onPlan: @escaping @MainActor @Sendable (Data) -> Void) {
        self.onPlan = onPlan
    }

    func activate() {
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Queues a finished workout for the phone. The system keeps it until the phone is in reach, across
    /// launches of either app.
    func send(workout data: Data) {
        WCSession.default.transferUserInfo([WatchWorkoutPayload.userInfoKey: data])
    }

    private func deliver(_ context: [String: Any]) {
        guard let data = context[WatchPlan.contextKey] as? Data else { return }
        let onPlan = self.onPlan
        Task { @MainActor in onPlan(data) }
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                 error: (any Error)?) {
        deliver(session.receivedApplicationContext)
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        deliver(applicationContext)
    }
}
