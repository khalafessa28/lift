import Foundation

/// What the assistant says on the home screen, from the coach snapshot (SPEC §11).
struct AssistantMessage: Hashable {
    var headline: String
    var detail: String?
    var mood: OrbMood

    static func greeting(now: Date, calendar: Calendar = .current) -> String {
        calendar.component(.hour, from: now) < 12 ? String(localized: "Good morning") : String(localized: "Good evening")
    }

    /// Protein one sitting can reasonably cover.
    static let oneMealProtein = 70.0

    static func make(from s: CoachSnapshot) -> AssistantMessage {
        guard let status = s.status, let targets = s.targets else {
            return AssistantMessage(headline: String(localized: "Let's start with your weight"),
                                    detail: String(localized: "A weigh-in lets me work out your daily needs."),
                                    mood: .thinking)
        }

        // Evening check: an incomplete day would distort the cumulative deficit (SPEC §15.2).
        let hour = Calendar.current.component(.hour, from: s.date)
        let checkHour = s.pattern.isTwoMeals ? min(23, s.pattern.eveningHour + 2) : 21
        if !s.dayComplete, hour >= checkHour, status.eaten.kcal > 0 {
            return AssistantMessage(headline: String(localized: "Is today's log complete?"),
                                    detail: s.pattern.isTwoMeals
                                        ? String(localized: "Log the maghrib meal so the cumulative deficit stays accurate.")
                                        : String(localized: "Log the rest of today's meals so the cumulative deficit stays accurate."),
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
            let detail: String
            if s.mealsLeft.count <= 1, proteinLeft > Self.oneMealProtein {
                // Two meals can't carry it all: suggest a small protein bridge.
                detail = String(localized: "One meal can't cover it all — add a protein snack like protein milk or Greek yogurt.")
            } else if s.pattern.isTwoMeals {
                detail = switch s.slot {
                case .breakfast: String(localized: "Your morning meal is a good start — suggestions are below.")
                case .dinner: String(localized: "The maghrib meal can close most of it — suggestions are below.")
                default: String(localized: "A protein snack can still help.")
                }
            } else {
                detail = switch s.slot {
                case .breakfast: String(localized: "Breakfast is a good start — suggestions are below.")
                case .lunch: String(localized: "Lunch is a good chance — suggestions are below.")
                case .dinner: String(localized: "Dinner can close most of it — suggestions are below.")
                case .snack: String(localized: "A protein snack can still help.")
                }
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
