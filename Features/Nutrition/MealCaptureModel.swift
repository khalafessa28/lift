import Foundation
import SwiftUI

/// The "What did you eat?" conversation: local matching first, then the AI, then a draft to confirm (SPEC §18.1).
@MainActor
@Observable
final class MealCaptureModel {
    enum Phase: Equatable {
        case idle
        case working
        case ready
    }

    private(set) var phase: Phase = .idle
    var items: [DraftItem] = []
    var slot: MealSlot
    /// The AI's one clarifying question; the next answer re-reads the description with it.
    private(set) var question: String?
    /// A short problem to show (offline, no key, nothing found).
    private(set) var problem: String?
    /// Words the library didn't know while the AI is off.
    private(set) var notFound: [String] = []
    let date: Date

    /// What was described so far, for follow-up answers.
    private var described: [String] = []
    /// Items the last AI answer produced; a follow-up answer replaces them.
    private var lastAIItems: Set<UUID> = []
    /// What the AI read last, so another model can read the same thing.
    private var lastAIRequest: (text: String, photo: Data?, mode: MealAIMode)?
    /// The model behind the AI items in the draft.
    private(set) var readBy: AIModel?
    /// The model reading right now, while the AI works.
    private(set) var readingWith: AIModel?
    /// What the owner described for the items being added, saved on each logged entry.
    private var input: String?

    init(date: Date, slot: MealSlot) {
        self.date = date
        self.slot = slot
    }

    /// Items with an amount; one still waiting for its amount isn't counted yet.
    var totals: Macros { items.filter { !$0.needsAmount }.map(\.macros).sum() }
    var isEmpty: Bool { items.isEmpty }
    /// How many items still need their amount before the meal can be logged.
    var missingAmounts: Int { items.count { $0.needsAmount } }

    // MARK: Text and voice

    func submit(_ text: String, app: AppModel) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        problem = nil

        // An answer to the AI's question: read the whole description again with it.
        if question != nil, app.aiReady {
            described.append(trimmed)
            input = described.joined(separator: "\n")
            await askAI(text: described.joined(separator: "\n"), photo: nil, mode: .meal, app: app, replacing: true)
            return
        }

        described = [trimmed]
        input = trimmed
        let own = app.repository.customFoods()
        let matcher = MealMatcher(library: app.library, extra: own.map(MealDraftBuilder.matchable),
                                  boosts: boosts(app))
        let match = matcher.match(trimmed)
        if let s = match.slot { slot = s }

        if match.isComplete {
            withAnimation(.smooth) {
                items += tagged(match.items.compactMap(MealDraftBuilder.item(from:)))
                phase = .ready
            }
            return
        }
        if app.aiReady {
            // Foods found in the list keep the list's values; only the rest goes to the AI.
            let found = tagged(match.items.compactMap(MealDraftBuilder.item(from:)))
            let rest = found.isEmpty ? trimmed : Self.unmatchedText(match)
            if !found.isEmpty {
                withAnimation(.smooth) { items += found }
            }
            described = [rest]
            await askAI(text: rest, photo: nil, mode: .meal, app: app, replacing: false)
        } else {
            withAnimation(.smooth) {
                items += tagged(match.items.compactMap(MealDraftBuilder.item(from:)))
                notFound += match.unmatched.map(\.text)
                if match.items.isEmpty { problem = String(localized: "I couldn't find that. Try other words, or search the list.") }
                phase = .ready
            }
        }
    }

    /// Items carry what the owner described, so the logged entry keeps it.
    private func tagged(_ new: [DraftItem], input: String? = nil) -> [DraftItem] {
        new.map { item in
            var item = item
            item.inputText = input ?? self.input
            return item
        }
    }

    /// The parts nothing in the list matched, amounts included ("2 تميس، كوب عصير مانجو").
    nonisolated static func unmatchedText(_ match: MealMatch) -> String {
        match.unmatched.map { $0.phrase.tokens.joined(separator: " ") }.joined(separator: "، ")
    }

    // MARK: Camera

    func submitPhoto(_ jpeg: Data, mode: MealAIMode, note: String, app: AppModel) async {
        problem = nil
        guard app.aiReady else {
            problem = String(localized: "Reading photos needs the assistant: add an API key in Settings.")
            return
        }
        described = [note]
        input = note.isEmpty ? "photo" : "photo: \(note)"
        await askAI(text: note, photo: jpeg, mode: mode, app: app, replacing: false)
    }

    func scanned(barcode: String, app: AppModel) async {
        problem = nil
        if let food = app.repository.customFoods().first(where: { $0.barcode == barcode }) {
            withAnimation(.smooth) {
                items += tagged([MealDraftBuilder.item(from: food)], input: "barcode: \(barcode)")
                phase = .ready
            }
            return
        }
        phase = .working
        do {
            let product = try await OpenFoodFacts().product(barcode: barcode)
            withAnimation(.smooth) {
                items += tagged([MealDraftBuilder.item(from: product)], input: "barcode: \(barcode)")
                phase = .ready
            }
        } catch OpenFoodFacts.LookupError.offline {
            finish(problem: String(localized: "No internet connection — the barcode can't be looked up now."))
        } catch {
            finish(problem: String(localized: "This product isn't in the barcode database. A photo of its label works too."))
        }
    }

    // MARK: AI

    /// Models that could read the last AI request again, to compare with the one that did.
    func otherModels(app: AppModel) -> [AIModel] {
        guard lastAIRequest != nil, !lastAIItems.isEmpty, let readBy else { return [] }
        return AIProvider.allCases.filter(app.hasAIKey).map(app.profile.aiModel(for:)).filter { $0 != readBy }
    }

    /// Reads the last request again with another model, replacing the AI items in the draft.
    func readAgain(with model: AIModel, app: AppModel) async {
        guard let last = lastAIRequest else { return }
        problem = nil
        await askAI(text: last.text, photo: last.photo, mode: last.mode, app: app, replacing: true, model: model)
    }

    private func askAI(text: String, photo: Data?, mode: MealAIMode, app: AppModel, replacing: Bool,
                       model: AIModel? = nil) async {
        guard let ai = model.flatMap(app.mealAI(for:)) ?? app.mealAI else { return }
        lastAIRequest = (text, photo, mode)
        readingWith = ai.model
        defer { readingWith = nil }
        phase = .working
        let own = app.repository.customFoods()
        do {
            let result = try await ai.read(
                text: text, photoJPEG: photo, mode: mode, library: app.library,
                ownFoods: app.aiOwnFoods(),
                languageCode: L10n.isArabic ? "Arabic" : "English")
            let ownMatchable = own.map(MealDraftBuilder.matchable)
            var new = result.items.map { MealDraftBuilder.item(from: $0, library: app.library, ownFoods: ownMatchable) }
            for i in new.indices { new[i].aiModel = ai.model }   // kept on the logged entries, to compare models
            new = tagged(new)
            withAnimation(.smooth) {
                if replacing { items.removeAll { lastAIItems.contains($0.id) } }
                items += new
                lastAIItems = Set(new.map(\.id))
                readBy = new.isEmpty ? nil : ai.model
                question = result.question.flatMap { $0.isEmpty ? nil : $0 }
                if let s = result.slot { slot = s }
                notFound = []
                if new.isEmpty { problem = String(localized: "I couldn't find any food in that.") }
                phase = .ready
            }
        } catch let error as AIError {
            finish(problem: Self.message(for: error))
        } catch {
            finish(problem: Self.message(for: .badResponse))
        }
    }

    private func finish(problem: String) {
        withAnimation(.smooth) {
            self.problem = problem
            phase = items.isEmpty ? .idle : .ready
        }
    }

    static func message(for error: AIError) -> String {
        switch error {
        case .noKey: String(localized: "Add an API key in Settings to use the assistant.")
        case .offline: String(localized: "No internet connection. Foods from the list still work offline.")
        case .unauthorized: String(localized: "The API key was rejected. Check it in Settings.")
        case .rateLimited, .overloaded, .server: String(localized: "The assistant is busy. Try again in a moment.")
        case .rejected(let detail): String(localized: "The service refused the request: \(detail)")
        case .refusal, .noResult, .badResponse: String(localized: "The assistant couldn't read that. Try describing it differently.")
        }
    }

    // MARK: Draft

    func remove(_ item: DraftItem) {
        withAnimation(.smooth) {
            items.removeAll { $0.id == item.id }
            if items.isEmpty { phase = .idle; question = nil; readBy = nil }
        }
    }

    func clearNotFound(_ word: String) { notFound.removeAll { $0 == word } }

    /// Logs the draft and starts over. Returns how many items were logged.
    @discardableResult
    func log(app: AppModel) -> Int {
        let count = items.count
        MealDraftBuilder.log(items, slot: slot, date: date, model: app)
        withAnimation(.smooth) {
            items = []
            question = nil
            notFound = []
            described = []
            lastAIItems = []
            lastAIRequest = nil
            readBy = nil
            input = nil
            phase = .idle
        }
        return count
    }

    /// Foods logged often in the last month rank first when names tie.
    private func boosts(_ app: AppModel) -> [String: Double] {
        let counts = app.repository.usage(now: date).counts
        guard let top = counts.values.max(), top > 0 else { return [:] }
        return counts.mapValues { Double($0) / Double(top) }
    }
}
