import SwiftUI

/// Which plates go on each side of the bar for a weight (SPEC §7). Plates and bars are in kg.
struct PlateSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var target: Double
    @State private var bar: Double = 20

    var body: some View {
        let profile = model.training.profile()
        let load = PlateCalculator.load(target: target, bar: bar, plates: profile.plates)
        let bars = Array(Set(PlateCalculator.standardBars + [profile.barWeightKg])).sorted(by: >)
        NavigationStack {
            Form {
                Section {
                    Stepper(value: $target, in: 0...400, step: 2.5) {
                        LabeledContent("Target", value: kg(target))
                    }
                    Picker("Bar", selection: $bar) {
                        ForEach(bars, id: \.self) { Text(kg($0)).tag($0) }
                    }
                }
                Section {
                    BarDiagram(plates: load.perSide)
                        .frame(height: 110)
                        .listRowBackground(Color.clear)
                    if load.perSide.isEmpty {
                        Text("The bar alone.").foregroundStyle(.secondary)
                    } else {
                        LabeledContent("Each side") {
                            Text(load.perSide.map { $0.decimals(2) }.joined(separator: " + "))
                                .monospacedDigit()
                        }
                    }
                    LabeledContent("Total", value: kg(load.total))
                    if !load.isExact {
                        Label("Exactly \(kg(target)) can't be loaded with your plates; this is the nearest.",
                              systemImage: "exclamationmark.triangle")
                            .font(.callout).foregroundStyle(Theme.amber)
                    }
                } header: {
                    Text("Load")
                } footer: {
                    Text("Plates in kg. Change your bar and plates in Settings → Training.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(AssistantBackground())
            .navigationTitle(Text("Plate calculator"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { bar = profile.barWeightKg }
        }
        .presentationDetents([.medium, .large])
    }

    private func kg(_ value: Double) -> String {
        "\(value.decimals(2)) \(String(localized: WeightUnit.kg.title))"
    }
}

/// One side of the bar: plates from the collar outwards, sized by weight.
private struct BarDiagram: View {
    var plates: [Double]

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            HStack(spacing: 3) {
                Capsule().fill(.gray.opacity(0.6)).frame(width: 46, height: 10)
                Rectangle().fill(.gray.opacity(0.8)).frame(width: 8, height: 26)
                ForEach(Array(plates.enumerated()), id: \.offset) { _, plate in
                    RoundedRectangle(cornerRadius: 3)
                        .fill(color(plate))
                        .frame(width: plate >= 10 ? 16 : 11, height: h * height(plate))
                        .overlay(
                            Text(plate.decimals(2)).font(.system(size: 8, weight: .bold)).foregroundStyle(.black)
                                .rotationEffect(.degrees(-90)).fixedSize()
                        )
                }
                Capsule().fill(.gray.opacity(0.6)).frame(width: 30, height: 10)
                Spacer(minLength: 0)
            }
            .frame(maxHeight: .infinity)
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }

    private func height(_ kg: Double) -> CGFloat {
        switch kg {
        case 20...: 1
        case 15..<20: 0.85
        case 10..<15: 0.7
        case 5..<10: 0.5
        default: 0.35
        }
    }

    /// Calibrated-plate colours.
    private func color(_ kg: Double) -> Color {
        switch kg {
        case 25: .red
        case 20: .blue
        case 15: .yellow
        case 10: .green
        default: .white.opacity(0.85)
        }
    }
}

/// The colour for reps in reserve: 0 is failure, 1–2 hard, 3 and up easy (SPEC phase 2 #8).
@MainActor
enum RIRStyle {
    static func color(_ rir: Int?) -> Color {
        switch rir {
        case 0: .red
        case 1, 2: Theme.amber
        case .some: Theme.mint
        case nil: .secondary
        }
    }
}
