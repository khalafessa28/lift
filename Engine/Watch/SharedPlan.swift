import Foundation

/// The plan the watch app shares with its watch face card through the app group (SPEC phase 2W #7).
enum SharedPlan {
    static let appGroup = "group.dev.personal.lift.63npnk"
    static let key = "watchPlan"
    static let widgetKind = "TodayWorkout"

    static var defaults: UserDefaults? { UserDefaults(suiteName: appGroup) }

    static func read() -> WatchPlan? {
        defaults?.data(forKey: key).flatMap(WatchPlan.decode)
    }

    static func write(_ data: Data) {
        defaults?.set(data, forKey: key)
    }
}
