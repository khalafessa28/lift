import Foundation

/// When the evening protein reminder should fire — SPEC §12.
enum ReminderRule {
    static let minimumProteinGap = 20.0

    /// Today at `hour`:00 if enabled, more than 20 g of protein remain and that time is still ahead; else nil.
    static func fireDate(enabled: Bool, hour: Int, proteinRemaining: Double?, now: Date,
                         calendar: Calendar = .current) -> Date? {
        guard enabled, let remaining = proteinRemaining, remaining > minimumProteinGap,
              let fire = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: now),
              fire > now else { return nil }
        return fire
    }
}
