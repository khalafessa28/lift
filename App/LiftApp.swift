import SwiftData
import SwiftUI

@main
struct LiftApp: App {
    let container: ModelContainer
    let library: FoodLibrary

    init() {
        do {
            container = try Persistence.makeContainer()
        } catch {
            fatalError("Could not open the local database: \(error)")
        }
        library = (try? FoodLibrary.loadBundled()) ?? .empty
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(\.foodLibrary, library)
        }
        .modelContainer(container)
    }
}

extension EnvironmentValues {
    @Entry var foodLibrary: FoodLibrary = .empty
}
