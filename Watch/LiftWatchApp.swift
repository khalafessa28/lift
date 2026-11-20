import SwiftUI

/// Apple Watch companion (SPEC phase 2W). Runs on its own; the iPhone stays the source of truth
/// and the two talk only through WatchConnectivity (no network).
@main
struct LiftWatchApp: App {
    @State private var store = WatchStore()
    @State private var health = WorkoutSessionManager()

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environment(store)
                .environment(health)
                .task { store.start() }
        }
    }
}
