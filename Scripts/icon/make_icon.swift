// Draws the app icon (1024×1024 PNG): the assistant orb on a midnight/purple background.
// Usage (repo root):
//   xcrun -sdk macosx swiftc -O Scripts/icon/make_icon.swift -o build/make_icon && \
//   build/make_icon Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png
import AppKit
import CoreGraphics

let size = 1024
let path = CommandLine.arguments.dropFirst().first ?? "AppIcon.png"
let space = CGColorSpace(name: CGColorSpace.sRGB)!
guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                          space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(1) }

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

let s = CGFloat(size)
let center = CGPoint(x: s / 2, y: s / 2)

// Background: midnight with a purple wash from the top.
ctx.setFillColor(color(0x0C0A1C))
ctx.fill(CGRect(x: 0, y: 0, width: s, height: s))
let wash = CGGradient(colorsSpace: space, colors: [color(0x8E1B86, 0.9), color(0x8E1B86, 0)] as CFArray,
                      locations: [0, 1])!
ctx.drawLinearGradient(wash, start: CGPoint(x: s / 2, y: s), end: CGPoint(x: s / 2, y: s * 0.35), options: [])

// Halo.
let halo = CGGradient(colorsSpace: space, colors: [color(0xC026D3, 0.55), color(0x7C3AED, 0.25), color(0x7C3AED, 0)] as CFArray,
                      locations: [0.45, 0.62, 1])!
ctx.drawRadialGradient(halo, startCenter: center, startRadius: 0, endCenter: center, endRadius: s * 0.48, options: [])

let radius = s * 0.30
let ringHex: [UInt32] = [0xD946EF, 0x8B5CF6, 0xC4B5FD, 0x7C3AED, 0xD946EF]

/// Colour at position t (0…1) around the ring.
func ringColor(_ t: CGFloat) -> CGColor {
    let scaled = t * CGFloat(ringHex.count - 1)
    let i = min(Int(scaled), ringHex.count - 2)
    let f = scaled - CGFloat(i)
    func comps(_ h: UInt32) -> [CGFloat] {
        [CGFloat((h >> 16) & 0xFF) / 255, CGFloat((h >> 8) & 0xFF) / 255, CGFloat(h & 0xFF) / 255]
    }
    let a = comps(ringHex[i]), b = comps(ringHex[i + 1])
    return CGColor(srgbRed: a[0] + (b[0] - a[0]) * f, green: a[1] + (b[1] - a[1]) * f,
                   blue: a[2] + (b[2] - a[2]) * f, alpha: 1)
}

/// Fills the current clip with a conic sweep made of thin wedges.
func drawConic(start: CGFloat) {
    let steps = 360
    for k in 0..<steps {
        let a0 = start + CGFloat(k) / CGFloat(steps) * 2 * .pi
        let a1 = start + CGFloat(k + 1) / CGFloat(steps) * 2 * .pi + 0.01
        ctx.move(to: center)
        ctx.addArc(center: center, radius: s, startAngle: a0, endAngle: a1, clockwise: false)
        ctx.closePath()
        ctx.setFillColor(ringColor(CGFloat(k) / CGFloat(steps)))
        ctx.fillPath()
    }
}

// Glow strokes (wide and faint → narrow and bright), each clipped to a ring.
for (width, alpha) in [(CGFloat(120), 0.10), (80, 0.18), (48, 0.35), (26, 0.7), (12, 1.0)] {
    ctx.saveGState()
    ctx.setAlpha(alpha)
    ctx.addEllipse(in: CGRect(x: center.x - radius - width / 2, y: center.y - radius - width / 2,
                              width: 2 * radius + width, height: 2 * radius + width))
    ctx.addEllipse(in: CGRect(x: center.x - radius + width / 2, y: center.y - radius + width / 2,
                              width: 2 * radius - width, height: 2 * radius - width))
    ctx.clip(using: .evenOdd)
    drawConic(start: .pi / 3)
    ctx.restoreGState()
}

// Sphere.
ctx.saveGState()
let body = CGRect(x: center.x - radius * 0.93, y: center.y - radius * 0.93, width: radius * 1.86, height: radius * 1.86)
ctx.addEllipse(in: body)
ctx.clip()
let sphere = CGGradient(colorsSpace: space, colors: [color(0x2A2A30), color(0x0C0A1C), color(0x050508)] as CFArray,
                        locations: [0, 0.6, 1])!
let light = CGPoint(x: center.x - radius * 0.3, y: center.y + radius * 0.35)
ctx.drawRadialGradient(sphere, startCenter: light, startRadius: 0, endCenter: light, endRadius: radius * 1.5, options: [])
ctx.restoreGState()

// Eyes.
ctx.setFillColor(color(0xFFFFFF))
let eyeW = radius * 0.17, eyeH = radius * 0.34, gap = radius * 0.22
for side in [-1.0, 1.0] {
    let rect = CGRect(x: center.x + CGFloat(side) * gap - eyeW / 2, y: center.y - eyeH / 2, width: eyeW, height: eyeH)
    ctx.addPath(CGPath(roundedRect: rect, cornerWidth: eyeW / 2, cornerHeight: eyeW / 2, transform: nil))
    ctx.fillPath()
}

guard let image = ctx.makeImage(),
      let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { exit(1) }
try png.write(to: URL(fileURLWithPath: path))
print("wrote \(path)")
