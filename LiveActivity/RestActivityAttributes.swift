import ActivityKit
import Foundation

/// The rest between sets on the lock screen and in the Dynamic Island (SPEC §4, phase 3 #2).
/// Shared by the app (which starts, updates and ends it) and the widget extension (which draws it).
/// Everything is local: no push updates, nothing leaves the iPhone.
struct RestActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable, Sendable {
        var restStart: Date
        var restEnd: Date
        /// The exercise of the next set, already in the app's language; nil after the last set.
        var next: String?
        /// "Set 2 of 3 · 60 kg × 8", already formatted by the app.
        var detail: String?
    }

    /// The session's name, e.g. "Upper A".
    var title: String
}
