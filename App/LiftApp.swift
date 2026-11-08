import SwiftData
import SwiftUI

@main
struct LiftApp: App {
    @State private var model: AppModel

    init() {
        let container: ModelContainer
        do {
            let args = ProcessInfo.processInfo.arguments
            container = try Persistence.makeContainer(inMemory: args.contains("-demo") || args.contains("-fresh"))
        } catch {
            fatalError("Could not open the local database: \(error)")
        }
        let library = (try? FoodLibrary.loadBundled()) ?? .empty
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-demo") {
            DemoData.seed(NutritionRepository(context: container.mainContext), library: library)
        }
        #endif
        _model = State(initialValue: AppModel(container: container, library: library))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
        }
        .modelContainer(model.container)
    }
}
