import SwiftUI

/// W1 placeholder: today's workout arrives from the iPhone in W2.
struct WatchRootView: View {
    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                Image(systemName: "dumbbell.fill")
                    .font(.title2)
                    .foregroundStyle(.tint)
                Text("No workout yet")
                    .font(.headline)
                Text("Today's workout from your iPhone plan will appear here.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .navigationTitle(Text(verbatim: "Lift"))
        }
    }
}

#Preview {
    WatchRootView()
}
