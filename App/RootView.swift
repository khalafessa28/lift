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
        .alert("Something went wrong", isPresented: errorShown) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.lastError ?? "")
        }
        .task { await model.refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await model.refresh() } }
        }
    }

    /// Errors the model records (saving, Health access) are shown once, then cleared.
    private var errorShown: Binding<Bool> {
        Binding(get: { model.lastError != nil }, set: { if !$0 { model.lastError = nil } })
    }
}
