import Foundation

enum AppTab: Hashable {
    case assistant, training, diet, progress, steps
}

/// What the assistant does after a typed or spoken request.
enum AssistantAction: Equatable {
    case none
    case open(AssistantPanel)
    case settings
    case suggestions
    case logWeight(kg: Double)
}

/// The assistant's answer to a request — SPEC §14.
struct AssistantReply: Equatable {
    var text: String
    var action: AssistantAction

    @MainActor
    static func make(for intent: AssistantIntent, snapshot s: CoachSnapshot, unit: WeightUnit) -> AssistantReply {
        switch intent {
        case .logMeal:
            return AssistantReply(text: String(localized: "Here's the meal log."), action: .open(.logMeal))
        case .diet:
            return AssistantReply(text: String(localized: "Here's today's report."), action: .open(.diet))
        case .results:
            return AssistantReply(text: String(localized: "Here's your progress."), action: .open(.results))
        case .steps:
            return AssistantReply(text: String(localized: "Here are your steps."), action: .open(.steps))
        case .weight:
            return AssistantReply(text: String(localized: "Let's log your weight."), action: .open(.weight))
        case .settings:
            return AssistantReply(text: String(localized: "Here are the settings."), action: .settings)
        case .logWeight(let value):
            let kg = unit.toKg(value)
            return AssistantReply(text: String(localized: "Saved: \(value.decimals(1)) \(String(localized: unit.title))."),
                                  action: .logWeight(kg: kg))
        case .proteinLeft:
            guard let status = s.status else { return needsWeight }
            let left = status.remaining.protein
            return AssistantReply(text: left > 0.5 ? String(localized: "\(left.whole) g of protein left today.")
                                                   : String(localized: "Protein target reached today."),
                                  action: .none)
        case .caloriesLeft:
            guard let status = s.status else { return needsWeight }
            let left = status.remaining.kcal
            return AssistantReply(text: left >= 0 ? String(localized: "\(left.whole) kcal left today.")
                                                  : String(localized: "\((-left).whole) kcal over today's target"),
                                  action: .none)
        case .suggestMeal:
            guard s.status != nil else { return needsWeight }
            guard let top = s.suggestions.first else {
                return AssistantReply(text: String(localized: "Nothing to add right now — today is covered."), action: .none)
            }
            let name = L10n.name(en: top.titleEn, ar: top.titleAr)
            let m = top.macros
            return AssistantReply(
                text: String(localized: "Suggestion: \(name) — \(m.kcal.whole) kcal, protein \(m.protein.whole) g, carbs \(m.carbs.whole) g, fat \(m.fat.whole) g."),
                action: .suggestions)
        case .remainingToday:
            guard let status = s.status else { return needsWeight }
            let r = status.remaining
            return AssistantReply(
                text: String(localized: "Left today: \(max(0, r.kcal).whole) kcal, protein \(max(0, r.protein).whole) g, carbs \(max(0, r.carbs).whole) g, fat \(max(0, r.fat).whole) g."),
                action: .open(.diet))
        case .unknown:
            return AssistantReply(
                text: String(localized: "I can log meals, show your daily report, progress, steps or weight — or tell you how much protein is left."),
                action: .none)
        }
    }

    private static var needsWeight: AssistantReply {
        AssistantReply(text: String(localized: "A weigh-in lets me work out your daily needs."), action: .open(.weight))
    }
}
