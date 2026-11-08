import Foundation

/// Search normalization: case and diacritics ignored; Arabic letter variants unified (SPEC §10.2).
enum SearchText {
    private static let arabicMap: [Character: Character] = [
        "أ": "ا", "إ": "ا", "آ": "ا", "ٱ": "ا",
        "ة": "ه", "ى": "ي", "ؤ": "و", "ئ": "ي",
    ]

    static func normalize(_ text: String) -> String {
        var out = ""
        for scalar in text.lowercased().unicodeScalars {
            switch scalar.value {
            case 0x064B...0x065F, 0x0670, 0x0640:   // harakat, superscript alef, tatweel
                continue
            default:
                let ch = Character(scalar)
                out.append(arabicMap[ch] ?? ch)
            }
        }
        let folded = out.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil)
        let cleaned = folded.map { $0.isLetter || $0.isNumber ? $0 : " " }
        return String(cleaned).split(separator: " ").joined(separator: " ")
    }
}
