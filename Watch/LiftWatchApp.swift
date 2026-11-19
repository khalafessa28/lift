import SwiftUI

/// Apple Watch companion (SPEC phase 2W). Runs on its own; the iPhone stays the source of truth
/// and the two talk only through WatchConnectivity (no network).
@main
struct LiftWatchApp: App {
    var body: some Scene {
        WindowGroup {
            WatchRootView()
        }
    }
}
