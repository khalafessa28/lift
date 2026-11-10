import Foundation

/// What the assistant says on the home screen, from the coach snapshot (SPEC §11). Suggestions live on
/// their own screen, so the copy doesn't point "below".
struct AssistantMessage: Hashable {
    var headline: String
    var detail: String?
    var mood: OrbMood

    static func greeting(now: Date, calendar: Calendar = .current) -> String {
        calendar.component(.hour, from: now) < 12 ? String(localized: "Good morning") : String(localized: "Good evening")
    }

    static func make(from s: CoachSnapshot) -> AssistantMessage {
        guard let status = s.status, let targets = s.targets else {
            return AssistantMessage(headline: String(localized: "Let's start with your weight"),
                                    detail: String(localized: "A weigh-in lets me work out your daily needs."),
                                    mood: .thinking)
        }

        // Evening check: an incomplete day would distort the cumulative deficit (SPEC §15.2).
        let hour = Calendar.current.component(.hour, from: s.date)
        if !s.dayComplete, hour >= 21, status.eaten.kcal > 0 {
            return AssistantMessage(headline: String(localized: "Is today's log complete?"),
                                    detail: String(localized: "Log anything still missing so the weekly balance stays accurate."),
                                    mood: .thinking)
        }

        if let plan = s.compensation, plan.surplusKcal >= CompensationAdvisor.minSurplusKcal {
            var detail: String?
            for action in plan.actions {
                if case let .extraSteps(steps, _, _) = action {
                    detail = String(localized: "\(steps.text) extra steps will balance most of it.")
                    break
                }
            }
            return AssistantMessage(
                headline: String(localized: "\(plan.surplusKcal.whole) kcal over today's target"),
                detail: detail, mood: .concerned)
        }

        if status.flags.contains(.fatOver), s.mealsLeft > 0 {
            return AssistantMessage(headline: String(localized: "Fat is above target"),
                                    detail: String(localized: "Keep the rest of today's meals lean — calories are still fine."),
                                    mood: .concerned)
        }

        // Some of the day still open: all four values alike, none singled out.
        let r = status.remaining
        if ReminderRule.hasGap(remaining: r, target: targets.macros) {
            return AssistantMessage(
                headline: String(localized: "Left today: \(max(0, r.kcal).whole) kcal, protein \(max(0, r.protein).whole) g, carbs \(max(0, r.carbs).whole) g, fat \(max(0, r.fat).whole) g."),
                detail: nil, mood: .calm)
        }

        return AssistantMessage(headline: String(localized: "Today is on track"), detail: nil, mood: .happy)
    }
}
