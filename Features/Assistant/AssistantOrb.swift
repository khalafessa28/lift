import SwiftUI

enum OrbMood: Hashable, Sendable {
    case calm, happy, thinking, concerned
}

/// The assistant: a dark sphere wrapped in overlapping, fluid glowing rings that pulse gently,
/// with a companion face (eyes look around, blink and react to the day).
/// With `voice`, the rings swell with the live input level while you talk. The orb reads the level itself,
/// inside its own frame timeline, so the screen around it (glass buttons, menus) doesn't redraw at audio rate.
struct AssistantOrb: View {
    var mood: OrbMood = .calm
    /// When the assistant last "spoke" — drives the ripple burst.
    var speakingSince: Date = .distantPast
    var voice: VoiceInput?
    var showsFace = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let colors = Theme.ring
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: reduceMotion)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let burst = max(0, 1 - timeline.date.timeIntervalSince(speakingSince) / 1.8)
            let energy = reduceMotion ? 0 : min(1, burst + (voice?.level ?? 0))
            Canvas { context, size in
                draw(in: &context, size: size, t: reduceMotion ? 0 : t, energy: energy, colors: colors)
            }
        }
        .accessibilityHidden(true)
    }

    private func draw(in context: inout GraphicsContext, size: CGSize, t: Double, energy: Double, colors: [Color]) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let radius = min(size.width, size.height) * 0.31 * (1 + 0.025 * sin(t * 1.6) + 0.05 * energy)

        // Ripples spreading out.
        for i in 0..<3 {
            let progress = (t / 3.4 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
            let r = radius * (1.05 + 0.5 * progress)
            let shading = GraphicsContext.Shading.conicGradient(Gradient(colors: colors), center: center,
                                                                angle: .radians(-t * 0.3))
            context.drawLayer { layer in
                layer.opacity = (1 - progress) * (0.08 + 0.30 * energy)
                layer.stroke(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r)),
                             with: shading, style: StrokeStyle(lineWidth: 1.2 + 2 * energy))
            }
        }

        // Halo.
        context.drawLayer { layer in
            layer.addFilter(.blur(radius: radius * 0.35))
            layer.opacity = 0.55 + 0.25 * energy
            layer.fill(Path(ellipseIn: CGRect(x: center.x - radius * 1.05, y: center.y - radius * 1.05,
                                              width: radius * 2.1, height: radius * 2.1)),
                       with: .conicGradient(Gradient(colors: colors), center: center, angle: .radians(t * 0.4)))
        }

        // The sphere.
        let sphere = Path(ellipseIn: CGRect(x: center.x - radius * 0.95, y: center.y - radius * 0.95,
                                            width: radius * 1.9, height: radius * 1.9))
        context.fill(sphere, with: .radialGradient(
            Gradient(colors: [Color(white: 0.14), Theme.night, Color(white: 0.02)]),
            center: CGPoint(x: center.x - radius * 0.3, y: center.y - radius * 0.35),
            startRadius: 0, endRadius: radius * 1.5))

        // Three fluid rings, slightly offset and out of phase — the organic "liquid" edge.
        let layers: [(scale: Double, speed: Double, phase: Double, width: Double, alpha: Double)] = [
            (1.00, 0.50, 0.0, 0.10, 0.95),
            (0.97, -0.35, 2.1, 0.06, 0.75),
            (1.03, 0.28, 4.2, 0.045, 0.6),
        ]
        for layer in layers {
            let drift = CGPoint(x: center.x + radius * 0.025 * cos(t * 0.7 + layer.phase),
                                y: center.y + radius * 0.025 * sin(t * 0.9 + layer.phase))
            let path = fluidCircle(center: drift, radius: radius * layer.scale, t: t * (1 + layer.speed),
                                   phase: layer.phase, energy: energy)
            let shading = GraphicsContext.Shading.conicGradient(
                Gradient(colors: colors), center: drift, angle: .radians(t * layer.speed + layer.phase))
            context.drawLayer { glow in
                glow.addFilter(.blur(radius: radius * 0.09))
                glow.opacity = layer.alpha
                glow.stroke(path, with: shading, lineWidth: radius * layer.width * 2.2)
            }
            context.drawLayer { line in
                line.opacity = layer.alpha
                line.stroke(path, with: shading, lineWidth: max(1, radius * layer.width * 0.35))
            }
        }

        if showsFace {
            drawEyes(in: &context, center: center, radius: radius, t: t)
        }
    }

    private func fluidCircle(center: CGPoint, radius: CGFloat, t: Double, phase: Double, energy: Double) -> Path {
        var path = Path()
        let steps = 140
        for step in 0...steps {
            let a = Double(step) / Double(steps) * 2 * .pi
            let wobble = 0.022 * sin(3 * a + t * 1.2 + phase) + 0.014 * sin(5 * a - t * 0.8 + phase)
                + 0.008 * sin(7 * a + t * 1.9) + energy * 0.04 * sin(9 * a + t * 7)
            let r = radius * (1 + wobble)
            let p = CGPoint(x: center.x + r * cos(a), y: center.y + r * sin(a))
            if step == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        path.closeSubpath()
        return path
    }

    private func drawEyes(in context: inout GraphicsContext, center: CGPoint, radius: CGFloat, t: Double) {
        var gaze = CGPoint(x: radius * (0.10 * sin(t * 0.45) + 0.03 * sin(t * 1.7)),
                           y: radius * (0.06 * cos(t * 0.38)))
        if mood == .thinking { gaze = CGPoint(x: radius * 0.16, y: -radius * 0.14) }

        let phase = t.truncatingRemainder(dividingBy: 4.5)
        let openness = phase < 0.16 ? max(0.08, abs(phase - 0.08) / 0.08) : 1

        let eyeWidth = radius * 0.16
        var eyeHeight = radius * 0.30 * openness
        if mood == .concerned { eyeHeight *= 0.72 }
        let spacing = radius * 0.21

        for side in [-1.0, 1.0] {
            let c = CGPoint(x: center.x + side * spacing + gaze.x, y: center.y + gaze.y)
            if mood == .happy {
                var arc = Path()
                arc.addArc(center: CGPoint(x: c.x, y: c.y + radius * 0.06), radius: eyeWidth * 0.75,
                           startAngle: .degrees(200), endAngle: .degrees(340), clockwise: false)
                context.stroke(arc, with: .color(.white), style: StrokeStyle(lineWidth: eyeWidth * 0.55, lineCap: .round))
            } else {
                let rect = CGRect(x: c.x - eyeWidth / 2, y: c.y - eyeHeight / 2, width: eyeWidth, height: eyeHeight)
                context.fill(Path(roundedRect: rect, cornerRadius: eyeWidth / 2), with: .color(.white))
            }
        }
    }
}

/// Midnight page with a purple glow washing down from the top and up from the bottom.
struct AssistantBackground: View {
    var body: some View {
        ZStack {
            Theme.night
            LinearGradient(colors: [Theme.glow.opacity(0.85), Theme.glow.opacity(0.25), .clear],
                           startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.45))
            LinearGradient(colors: [.clear, Theme.glow.opacity(0.35)],
                           startPoint: UnitPoint(x: 0.5, y: 0.7), endPoint: .bottom)
        }
        .ignoresSafeArea()
    }
}

#Preview {
    ZStack {
        AssistantBackground()
        AssistantOrb(mood: .calm, speakingSince: .now).frame(width: 280, height: 280)
    }
}
