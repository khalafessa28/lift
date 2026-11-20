import FoundationModels
import SwiftUI

/// What the on-device model returns: wording, and foods picked from the given list (SPEC §4, phase 2 #12).
@Generable
struct GeneratedMealIdea {
    @Guide(description: "A short, friendly name for the meal")
    var title: String
    @Guide(description: "One to three food ids, copied exactly from the list", .count(1...3))
    var foodIds: [String]
    @Guide(description: "One short sentence on why this fits what is left today")
    var reason: String
}

/// A meal idea ready to show: the model's wording, values from the food list.
struct MealIdea: Equatable {
    var title: String
    var reason: String
    var items: [SuggestionItem]
    var total: Macros
}

/// On-device meal ideas with Apple's FoundationModels — only where the model is available and supports the
/// app's language. Nothing leaves the iPhone. The rule-based suggestions (SPEC §11.3) stay the default and the
/// fallback: the model only combines foods the rule-based engine already picked, and every number shown comes
/// from the food list, checked by `MealIdeaCheck`.
@MainActor @Observable
final class OnDeviceMealIdeas {
    enum Phase: Equatable { case idle, thinking, ready(MealIdea), failed(String?) }
    private(set) var phase: Phase = .idle
    /// Bumped per request, so a late answer or a timeout from an older request is ignored.
    private var attempt = 0
    static let timeout: Duration = .seconds(60)

    static var isAvailable: Bool {
        let model = SystemLanguageModel.default
        guard case .available = model.availability else { return false }
        return model.supportsLocale(Locale(identifier: L10n.languageCode))
    }

    func generate(candidates: [SuggestionItem], remaining: Macros) async {
        guard Self.isAvailable, !candidates.isEmpty else { phase = .failed(nil); return }
        phase = .thinking
        attempt += 1
        let mine = attempt
        let timer = Task {
            try? await Task.sleep(for: Self.timeout)
            guard !Task.isCancelled, attempt == mine else { return }
            attempt += 1
            phase = .failed(String(localized: "The model took too long to answer."))
        }
        defer { timer.cancel() }
        let arabic = L10n.isArabic
        let list = candidates.map { c in
            let m = c.macros
            return "\(c.ref) | \(arabic ? c.titleAr : c.titleEn) | \(m.kcal.rounded()) kcal, protein \(m.protein.rounded()) g, "
                + "carbs \(m.carbs.rounded()) g, fat \(m.fat.rounded()) g"
        }.joined(separator: "\n")
        let language = arabic ? "Arabic (gender-neutral, no gendered imperatives)" : "English"
        let instructions = """
            You suggest one meal for the rest of today from a fixed list of foods. Use only ids from the list, \
            copied exactly. Combine one to three foods that together fit what is left. Never invent foods, \
            amounts or numbers. Write the title and the reason in \(language).
            """
        let prompt = """
            Left today: \(remaining.kcal.rounded()) kcal, protein \(remaining.protein.rounded()) g, \
            carbs \(remaining.carbs.rounded()) g, fat \(remaining.fat.rounded()) g.
            Foods (id | name | values per serving):
            \(list)
            """
        do {
            let session = LanguageModelSession(instructions: instructions)
            let idea = try await session.respond(to: prompt, generating: GeneratedMealIdea.self).content
            guard attempt == mine else { return }
            let pool = candidates.map { MealIdeaCandidate(id: $0.ref, macros: $0.macros) }
            guard let checked = MealIdeaCheck.check(ids: idea.foodIds, candidates: pool, remaining: remaining) else {
                phase = .failed(nil)
                return
            }
            let items = checked.ids.compactMap { id in candidates.first { $0.ref == id } }
            phase = .ready(MealIdea(title: idea.title, reason: idea.reason, items: items, total: checked.total))
        } catch {
            guard attempt == mine else { return }
            // Kept for the owner's first tries on a real iPhone: the system's reason, shown small under the card.
            phase = .failed(error.localizedDescription)
        }
    }
}

/// The on-device idea card on the suggestions screen. Hidden where the model isn't available.
struct OnDeviceMealIdeaCard: View {
    @Environment(AppModel.self) private var model
    @State private var ideas = OnDeviceMealIdeas()
    var onLog: (SuggestionItem) -> Void

    var body: some View {
        GlassCard {
            Label("Meal idea on this iPhone", systemImage: "apple.intelligence").font(.headline).foregroundStyle(Theme.frost)
            switch ideas.phase {
            case .idle:
                Text("Puts two or three of today's suggestions together into one meal.")
                    .font(.footnote).foregroundStyle(.secondary)
                askButton
            case .thinking:
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Thinking…").font(.callout).foregroundStyle(.secondary)
                }
            case .ready(let idea):
                Text(idea.title).font(.title3.weight(.semibold))
                Text(idea.reason).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                ForEach(idea.items) { item in
                    HStack {
                        Text(L10n.name(en: item.titleEn, ar: item.titleAr)).font(.callout)
                        Spacer()
                        Text("\(item.macros.kcal.whole) kcal").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                        Button { onLog(item) } label: { Image(systemName: "plus.circle.fill") }
                            .accessibilityLabel(Text("Log \(L10n.name(en: item.titleEn, ar: item.titleAr))"))
                    }
                }
                Text("Together: \(idea.total.kcal.whole) kcal · P \(idea.total.protein.whole) · C \(idea.total.carbs.whole) · F \(idea.total.fat.whole)")
                    .font(.caption.weight(.semibold))
                askButton
            case .failed(let detail):
                Text("No idea this time — the suggestions above still fit what's left.")
                    .font(.footnote).foregroundStyle(.secondary)
                if let detail {
                    Text(verbatim: detail).font(.caption2).foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                askButton
            }
            Text("Made on this iPhone by Apple Intelligence; the values come from the food list.")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    private var askButton: some View {
        Button {
            Task { await ideas.generate(candidates: model.mealIdeaCandidates(), remaining: model.snapshot.status?.remaining ?? .zero) }
        } label: {
            Label(ideas.phase == .idle ? "Put a meal together" : "Another idea", systemImage: "sparkles")
        }
        .buttonStyle(.glass)
    }
}
