import SwiftUI

/// A frosted card in the Liquid Glass style.
struct GlassCard<Content: View>: View {
    var padding: CGFloat = 18
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular, in: .rect(cornerRadius: 26))
    }
}

/// "62 / 170 g" with a soft capsule bar.
struct MacroBar: View {
    var title: LocalizedStringResource
    var eaten: Double
    var target: Double
    var color: Color
    var unit: LocalizedStringResource = "g"

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.subheadline)
                Spacer()
                Text("\(eaten.whole) / \(target.whole) \(String(localized: unit))")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            GeometryReader { geo in
                let ratio = target > 0 ? min(1, eaten / target) : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.08))
                    Capsule().fill(eaten > target * 1.1 ? Theme.amber : color)
                        .frame(width: max(8, geo.size.width * ratio))
                }
            }
            .frame(height: 8)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Calories eaten vs target as a glowing ring.
struct CalorieRing: View {
    var eaten: Double
    var target: Double
    var lineWidth: CGFloat = 14

    var body: some View {
        let ratio = target > 0 ? min(1, eaten / target) : 0
        ZStack {
            Circle().stroke(.white.opacity(0.08), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: ratio)
                .stroke(AngularGradient(colors: Theme.ring, center: .center),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .environment(\.layoutDirection, .leftToRight)  // rings start at 12 o'clock in RTL too
                .shadow(color: Theme.aqua.opacity(0.5), radius: 8)
            VStack(spacing: 2) {
                Text(eaten.whole).font(.title.weight(.semibold).monospacedDigit())
                Text("of \(target.whole) kcal").font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Small rounded label.
struct Pill: View {
    var text: String
    var symbol: String?
    var tint: Color = Theme.mint

    var body: some View {
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol) }
            Text(text)
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(tint)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(tint.opacity(0.14), in: Capsule())
    }
}

struct SectionTitle: View {
    var title: LocalizedStringResource

    var body: some View {
        Text(title)
            .font(.headline)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
    }
}

/// Filled capsule with the purple→magenta gradient (the design's primary button).
struct GradientButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(Theme.buttonGradient, in: Capsule())
            .shadow(color: Theme.magenta.opacity(isEnabled ? 0.35 : 0), radius: 12, y: 4)
            .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.4)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.smooth(duration: 0.15), value: configuration.isPressed)
    }
}

/// The visible "not medical advice" note (SPEC §4, phase 1A #9).
struct DisclaimerText: View {
    var body: some View {
        Text("Targets are general estimates, not medical advice.")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }
}
