import Foundation
import WidgetKit

/// Keeps the iPhone's "Today's workout" widget (SPEC phase 3 #3) in step with the plan: the plan built for
/// the watch is stored in the app group, and the widget is redrawn only when it changed.
@MainActor
enum TodayWidget {
    private static var last: Data?

    static func update(_ plan: WatchPlan) {
        // `createdAt` changes on every build; compare without it so an unchanged plan doesn't redraw.
        var stable = plan
        stable.createdAt = .distantPast
        guard let key = try? stable.encoded(), key != last, let data = try? plan.encoded() else { return }
        last = key
        SharedPlan.write(data)
        WidgetCenter.shared.reloadTimelines(ofKind: SharedPlan.widgetKind)
    }
}
