import ActivityKit
import Foundation

/// Starts, updates and ends the rest Live Activity (SPEC §4, phase 3 #2). Local only: no push token.
/// `Activity` isn't `Sendable`, so only its id is kept; each update looks the activity up again off the main actor.
@MainActor
final class RestActivity {
    private var currentId: String?
    private var currentTitle: String?

    init() {
        // An activity left over from a previous run (the app was closed mid-rest) has nothing to show.
        // Only those that exist now, so a rest started right after can't be caught by this clean-up.
        let leftovers = Set(Activity<RestActivityAttributes>.activities.map(\.id))
        guard !leftovers.isEmpty else { return }
        Task.detached { await Self.end(where: { leftovers.contains($0) }) }
    }

    func show(title: String, start: Date, end: Date, next: String?, detail: String?) {
        let state = RestActivityAttributes.ContentState(restStart: start, restEnd: end, next: next, detail: detail)
        // Stale from the end of the rest: the card then says the rest is over, with no app code running.
        let content = ActivityContent(state: state, staleDate: end)
        if let id = currentId, currentTitle == title,
           Activity<RestActivityAttributes>.activities.contains(where: { $0.id == id && $0.activityState == .active }) {
            Task.detached { await Self.update(id: id, content: content) }
            return
        }
        endCurrent()
        guard ActivityAuthorizationInfo().areActivitiesEnabled,
              let activity = try? Activity.request(attributes: RestActivityAttributes(title: title), content: content,
                                                   pushType: nil) else { return }
        currentId = activity.id
        currentTitle = title
    }

    func endCurrent() {
        guard let id = currentId else { return }
        currentId = nil
        currentTitle = nil
        Task.detached { await Self.end(where: { $0 == id }) }
    }

    private nonisolated static func update(id: String, content: ActivityContent<RestActivityAttributes.ContentState>) async {
        for activity in Activity<RestActivityAttributes>.activities where activity.id == id {
            await activity.update(content)
        }
    }

    private nonisolated static func end(where matches: @Sendable (String) -> Bool) async {
        for activity in Activity<RestActivityAttributes>.activities where matches(activity.id) {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}
