import SwiftUI

/// Colour themes. `violet` follows the Design folder (midnight + purple/magenta glow);
/// `mint` is the earlier calm green/sky option. Chosen in Settings.
enum AppPalette: String, CaseIterable, Sendable {
    case violet, mint

    var title: LocalizedStringResource {
        switch self {
        case .violet: "Violet night"
        case .mint: "Calm mint"
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

/// Design tokens. RootView sets `palette` from the user's setting and rebuilds the tree when it changes.
@MainActor
enum Theme {
    static var palette: AppPalette = .violet
    private static var violet: Bool { palette == .violet }

    /// Page background base.
    static var night: Color { violet ? Color(hex: 0x0C0A1C) : Color(hex: 0x04090B) }
    /// Glow washed over the top and bottom of the page.
    static var glow: Color { violet ? Color(hex: 0x8E1B86) : Color(hex: 0x1F8F8A) }

    /// Main accent (rings, highlights).
    static var mint: Color { violet ? Color(hex: 0xA78BFA) : Color(hex: 0x66E3B3) }
    /// Button accent.
    static var aqua: Color { violet ? Color(hex: 0x8B5CF6) : Color(hex: 0x54DBEB) }
    /// Secondary accent.
    static var sky: Color { violet ? Color(hex: 0x818CF8) : Color(hex: 0x73BFFF) }
    /// Bright highlight.
    static var frost: Color { violet ? Color(hex: 0xF0ABFC) : Color(hex: 0xC7F5FF) }
    static var magenta: Color { violet ? Color(hex: 0xD946EF) : Color(hex: 0x3FD3A0) }
    static let amber = Color(hex: 0xFFC26B)

    static var calories: Color { magenta }
    static var protein: Color { mint }
    static var carbs: Color { sky }
    static var fat: Color { violet ? Color(hex: 0xF9A8D4) : Color(hex: 0xFFD08A) }

    static var ring: [Color] {
        violet ? [magenta, aqua, Color(hex: 0xC4B5FD), Color(hex: 0x7C3AED), magenta]
               : [mint, aqua, sky, frost, mint]
    }

    /// Filled call-to-action gradient (like the design's primary button).
    static var buttonGradient: LinearGradient {
        LinearGradient(colors: violet ? [Color(hex: 0xC026D3), Color(hex: 0x7C3AED)] : [mint, aqua],
                       startPoint: .leading, endPoint: .trailing)
    }
}

enum L10n {
    static var languageCode: String { Bundle.main.preferredLocalizations.first ?? "en" }
    static var isArabic: Bool { languageCode.hasPrefix("ar") }

    static func name(en: String, ar: String) -> String {
        isArabic && !ar.isEmpty ? ar : (en.isEmpty ? ar : en)
    }

    /// The phone's own region settings (digits, calendar), so text matches charts and system UI.
    static var calendar: Calendar { Calendar.current }
    static var locale: Locale { Locale.current }
}

extension Double {
    /// Rounded to a whole number, in the app's locale digits.
    var whole: String { Int(rounded()).formatted(.number.locale(L10n.locale)) }

    func decimals(_ digits: Int) -> String {
        formatted(.number.precision(.fractionLength(0...digits)).locale(L10n.locale))
    }

    /// Signed with a real minus sign, e.g. "−0.3", kept left-to-right inside Arabic text.
    func signed(_ digits: Int = 1) -> String {
        let scale = pow(10, Double(digits))
        let rounded = (self * scale).rounded() / scale
        let text = abs(rounded).decimals(digits)
        let sign = rounded > 0 ? "+" : rounded < 0 ? "−" : ""
        return "\u{2066}" + sign + text + "\u{2069}"
    }

    /// A signed percentage with the locale's percent sign inside the same left-to-right run,
    /// so Arabic shows "+٣٫٩٪" rather than the sign drifting to the far end.
    func signedPercent(_ digits: Int = 1) -> String {
        let scale = pow(10, Double(digits))
        let rounded = (self * scale).rounded() / scale
        let number = (abs(rounded) / 100).formatted(.percent.precision(.fractionLength(0...digits)).locale(L10n.locale))
        let sign = rounded > 0 ? "+" : rounded < 0 ? "−" : ""
        return "\u{2066}" + sign + number + "\u{2069}"
    }
}

extension Int {
    var text: String { formatted(.number.locale(L10n.locale)) }
}

/// Wraps children onto centered rows.
struct FlowLayout: Layout {
    var spacing: CGFloat = 10

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = makeRows(subviews, width: proposal.width ?? .infinity)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width ?? (rows.map(\.width).max() ?? 0), height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in makeRows(subviews, width: bounds.width) {
            var x = bounds.minX + (bounds.width - row.width) / 2
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
                                      proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func makeRows(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let extra = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if extra > width, !current.indices.isEmpty {
                rows.append(current)
                current = Row()
            }
            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}
