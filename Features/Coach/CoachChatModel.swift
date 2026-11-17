import Foundation
import SwiftUI

/// A plan the coach proposed, as shown in the chat (SPEC §19.3).
struct CoachProposal: Equatable {
    var draft: PlanDraft
    var issues: [PlanIssue]
    var profile: AITrainingProfile?
    var accepted = false
}

struct CoachLine: Identifiable, Equatable {
    let id = UUID()
    var fromOwner: Bool
    var text: String
    var exerciseIds: [String] = []
    var proposal: CoachProposal?
    var isError = false
}

/// The conversation with the coach: visible lines and the history as the provider saw it.
/// It lasts for the session only, like the assistant chat.
@MainActor
@Observable
final class CoachChatModel {
    private(set) var lines: [CoachLine] = []
    private(set) var history: [CoachMessage] = []
    private(set) var thinking = false

    var isEmpty: Bool { lines.isEmpty }

    func clear() {
        lines = []
        history = []
    }

    func send(_ text: String, app: AppModel) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !thinking else { return }
        lines.append(CoachLine(fromOwner: true, text: trimmed))
        guard let ai = app.coachAI else {
            lines.append(CoachLine(fromOwner: false, text: Self.message(for: .noKey), isError: true))
            return
        }
        thinking = true
        defer { thinking = false }
        do {
            let reply = try await ai.reply(to: trimmed, history: history, context: app.coachContext())
            history.append(CoachMessage(fromOwner: true, text: trimmed, raw: reply.ownerRaw))
            history.append(CoachMessage(fromOwner: false, text: reply.answer.message, raw: reply.coachRaw))
            let known = reply.answer.exerciseIds.filter { app.exercises.exercise(id: $0) != nil }
            var line = CoachLine(fromOwner: false, text: reply.answer.message, exerciseIds: Array(Set(known)).sorted())
            if let plan = reply.answer.plan {
                let draft = plan.draft(model: ai.model)
                var limits = app.trainingLimits
                if let p = reply.answer.profile {
                    limits = TrainingLimits(daysPerWeek: p.daysPerWeek,
                                            experience: TrainingExperience(rawValue: p.experience) ?? limits.experience,
                                            sessionMinutes: p.sessionMinutes)
                }
                line.proposal = CoachProposal(draft: draft,
                                              issues: PlanValidator.validate(draft, limits: limits,
                                                                             catalog: app.exercises.catalog),
                                              profile: reply.answer.profile)
            }
            lines.append(line)
        } catch let error as AIError {
            lines.append(CoachLine(fromOwner: false, text: Self.message(for: error), isError: true))
        } catch {
            lines.append(CoachLine(fromOwner: false, text: Self.message(for: .badResponse), isError: true))
        }
    }

    /// Uses a proposed plan: unknown exercises and classes are left out, the profile the interview learned is
    /// saved, and the plan becomes the active one.
    func accept(_ lineId: UUID, app: AppModel) {
        guard let index = lines.firstIndex(where: { $0.id == lineId }), var proposal = lines[index].proposal,
              !proposal.accepted else { return }
        if let p = proposal.profile { Self.apply(p, to: app.training.profile()) }
        app.usePlan(Self.sanitized(proposal.draft, library: app.exercises))
        proposal.accepted = true
        lines[index].proposal = proposal
    }

    /// The plan without exercises or classes the library doesn't have; gym days left empty are dropped.
    nonisolated static func sanitized(_ draft: PlanDraft, library: ExerciseLibrary) -> PlanDraft {
        var draft = draft
        draft.days = draft.days.compactMap { day in
            var day = day
            day.weekday = min(max(day.weekday, 1), 7)
            day.items = day.items.filter { library.exercise(id: $0.exerciseId) != nil && $0.sets > 0 }
            if day.kind == .class, library.gymClass(id: day.classId) == nil { return nil }
            if day.kind == .gym, day.items.isEmpty { return nil }
            return day
        }
        return draft
    }

    /// Saves what the interview learned, within sensible bounds.
    static func apply(_ p: AITrainingProfile, to profile: TrainingProfile) {
        profile.daysPerWeek = min(max(p.daysPerWeek, 1), 7)
        profile.preferredWeekdays = p.preferredWeekdays
        profile.modality = TrainingModality(rawValue: p.modality) ?? profile.modality
        profile.experience = TrainingExperience(rawValue: p.experience) ?? profile.experience
        profile.sessionMinutes = min(max(p.sessionMinutes, 15), 180)
        profile.limitations = p.limitations
        if let goal = p.goal.flatMap(TrainingGoal.init(rawValue:)) { profile.goal = goal }
        // The owner answered these in the chat and accepted the plan built on them.
        if profile.intakeAt == nil { profile.intakeAt = .now }
    }

    static func message(for error: AIError) -> String {
        switch error {
        case .noKey: String(localized: "The coach chat needs the AI assistant: add a key in Settings and turn on the coach.")
        case .offline: String(localized: "No internet connection. Your plan, the library and building a plan offline still work.")
        case .unauthorized: String(localized: "The API key was rejected. Check it in Settings.")
        case .rateLimited, .overloaded, .server: String(localized: "The coach is busy. Try again in a moment.")
        case .rejected(let detail): String(localized: "The service refused the request: \(detail)")
        case .refusal, .noResult, .badResponse: String(localized: "The coach couldn't answer that. Try asking differently.")
        }
    }
}
