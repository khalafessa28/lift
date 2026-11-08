import Foundation

/// What the assistant says on the home screen, from the coach snapshot (SPEC §11).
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

        if status.flags.contains(.fatOver), !s.mealsLeft.isEmpty {
            return AssistantMessage(headline: String(localized: "Fat is above target"),
                                    detail: String(localized: "Keep the rest of today's meals lean — calories are still fine."),
                                    mood: .concerned)
        }

        let proteinLeft = status.remaining.protein
        if proteinLeft > ReminderRule.minimumProteinGap {
            let detail: String = switch s.slot {
            case .breakfast: String(localized: "Breakfast is a good start — suggestions are below.")
            case .lunch: String(localized: "Lunch is a good chance — suggestions are below.")
            case .dinner: String(localized: "Dinner can close most of it — suggestions are below.")
            case .snack: String(localized: "A protein snack can still help.")
            }
            return AssistantMessage(headline: String(localized: "\(proteinLeft.whole) g of protein to go"),
                                    detail: detail, mood: .calm)
        }

        _ = targets
        return AssistantMessage(headline: String(localized: "Today is on track"),
                                detail: String(localized: "Protein and calories are right where they should be."),
                                mood: .happy)
    }
}
