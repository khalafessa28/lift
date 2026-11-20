import Foundation

/// Numbers and weights in the watch's language.
enum WatchFormat {
    /// Between items on one line. A middle dot next to Arabic digits reads as the Arabic zero (٠),
    /// so Arabic gets a comma.
    static var separator: String {
        Locale.current.language.languageCode?.identifier == "ar" ? "، " : " · "
    }

    /// "+15" / "−15" in the watch's digits.
    static func signedSeconds(_ value: Int) -> String {
        (value < 0 ? "−" : "+") + number(abs(value))
    }

    static func number(_ value: Int) -> String {
        value.formatted()
    }

    /// "62.5 kg" in the owner's unit.
    static func weight(_ kg: Double, unit: WeightUnit) -> String {
        let value = unit.fromKg(kg)
        let text = value.formatted(.number.precision(.fractionLength(0...1)))
        return unit == .kg ? String(localized: "\(text) kg") : String(localized: "\(text) lb")
    }

    /// "3 × 10" or "3 × 10–9" when the reps differ from set to set.
    static func sets(_ reps: [Int]) -> String {
        guard let first = reps.first else { return "" }
        let low = reps.min() ?? first, high = reps.max() ?? first
        let range = low == high ? number(first) : "\(number(high))–\(number(low))"
        return "\(number(reps.count)) × \(range)"
    }

    static func weekdayName(_ weekday: Int) -> String {
        let names = Calendar.current.standaloneWeekdaySymbols
        return names[(weekday - 1 + 7) % 7]
    }
}
