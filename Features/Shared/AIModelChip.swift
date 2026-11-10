import SwiftUI

/// The model that reads meals, shown while models are being compared (SPEC §18.3). Tapping it switches
/// to any model with a key. Hidden while the AI assistant is off.
struct AIModelChip: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.aiReady {
            let current = model.profile.aiModel
            Menu {
                Section("Logs meals") {
                    ForEach(model.aiModelsWithKeys) { m in
                        Button {
                            model.profile.aiModel = m
                            model.didChange()
                        } label: {
                            if m == current {
                                Label(m.name, systemImage: "checkmark")
                            } else {
                                Text(verbatim: m.name)
                            }
                        }
                    }
                }
            } label: {
                Label { Text(verbatim: current.name) } icon: { Image(systemName: "sparkles") }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.frost)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .glassEffect(.regular, in: .capsule)
            }
            .accessibilityLabel(Text("AI model: \(current.name)"))
            .accessibilityHint(Text("Choose the model that reads meals."))
        }
    }
}
