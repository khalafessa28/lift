import SwiftUI

/// Onboarding on first run, then the tabbed assistant. Dark-first design (Design folder).
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("palette") private var palette: String = AppPalette.violet.rawValue

    var body: some View {
        let _ = (Theme.palette = AppPalette(rawValue: palette) ?? .violet)
        Group {
            if model.profile.onboardingDone {
                MainTabView()
            } else {
                OnboardingView()
            }
        }
        .id(palette)
        .tint(Theme.mint)
        .preferredColorScheme(.dark)
        .task { await model.refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await model.refresh() } }
        }
    }
}
