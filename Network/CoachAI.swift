import Foundation

// The personal coach's conversation (SPEC §19.3). Only a training summary is sent: the profile, the plan,
// recent check-ins and the exercise catalogue — never the food diary, Health samples or the owner's name.

/// What the coach knows about the owner, built by the app for every message.
struct CoachContext: Sendable, Equatable {
    struct Exercise: Sendable, Equatable {
        var id: String
        var nameEn: String
        var nameAr: String
        var primary: [String]
        var equipment: String
    }

    struct GymClass: Sendable, Equatable {
        var id: String
        var nameEn: String
        var intensity: String
    }

    struct CheckIn: Sendable, Equatable {
        var daysAgo: Int
        var title: String
        var status: String
        var effort: Int?
        var soreness: Int?
    }

    var sex: String
    var age: Int
    /// Rounded to the kg.
    var weightKg: Int?
    var goal: String
    var daysPerWeek: Int
    var preferredWeekdays: [Int]
    var modality: String
    var experience: String
    var sessionMinutes: Int
    var limitations: String
    var hasPlan: Bool
    /// The active plan as plain text lines, if any.
    var planLines: [String]
    var checkIns: [CheckIn]
    var exercises: [Exercise]
    var classes: [GymClass]
    /// `Calendar` weekday of today (1 = Sunday).
    var todayWeekday: Int
    var languageCode: String
    /// The owner filled the intake form (or answered it in the chat). Until then the training profile
    /// holds defaults, not answers, and is not sent.
    var intakeDone: Bool = true
    /// `TrainingGoal` raw value from the intake; empty when unknown.
    var trainingGoal: String = ""
}

/// One message of the conversation as the provider saw it. `raw` is Claude's exact content (sent or
/// received), replayed unchanged so the history stays append-only.
struct CoachMessage: Sendable, Equatable {
    var fromOwner: Bool
    var text: String
    var raw: JSONValue?
}

/// A plan the coach proposes (SPEC §19.3). Only training days are listed; the rest are rest days.
struct AIPlan: Decodable, Sendable, Equatable {
    struct Day: Decodable, Sendable, Equatable {
        var weekday: Int
        var kind: String
        var title: String
        var classId: String?
        var cardioMinutes: Int?
        var items: [Item]

        enum CodingKeys: String, CodingKey {
            case weekday, kind, title, items, classId = "class_id", cardioMinutes = "cardio_minutes"
        }
    }

    struct Item: Decodable, Sendable, Equatable {
        var exerciseId: String
        var sets: Int
        var repsMin: Int
        var reps: Int
        var restSeconds: Int
        var note: String

        enum CodingKeys: String, CodingKey {
            case sets, reps, note, exerciseId = "exercise_id", repsMin = "reps_min", restSeconds = "rest_seconds"
        }
    }

    var name: String
    var rationale: String
    var days: [Day]

    /// As a plan draft, exactly as proposed (for the checker).
    func draft(model: AIModel) -> PlanDraft {
        PlanDraft(name: name, source: .ai, rationale: rationale, aiModel: model.rawValue, days: days.map { day in
            PlanDraft.Day(weekday: day.weekday, kind: PlanDayKind(rawValue: day.kind) ?? .gym, title: day.title,
                          classId: day.classId, cardioMinutes: day.cardioMinutes,
                          items: day.items.map {
                              .init(exerciseId: $0.exerciseId, sets: $0.sets, repsMin: $0.repsMin, reps: $0.reps,
                                    restSeconds: $0.restSeconds, note: $0.note)
                          })
        })
    }
}

/// What the interview learned about how the owner trains.
struct AITrainingProfile: Decodable, Sendable, Equatable {
    var daysPerWeek: Int
    var preferredWeekdays: [Int]
    var modality: String
    var experience: String
    var sessionMinutes: Int
    var limitations: String
    var goal: String?

    enum CodingKeys: String, CodingKey {
        case modality, experience, limitations, goal, daysPerWeek = "days_per_week",
             preferredWeekdays = "preferred_weekdays", sessionMinutes = "session_minutes"
    }
}

/// The coach's answer: a short message, exercises it talks about, and maybe a plan and the profile.
struct CoachAnswer: Decodable, Sendable, Equatable {
    var message: String
    var exerciseIds: [String]
    var plan: AIPlan?
    var profile: AITrainingProfile?

    enum CodingKeys: String, CodingKey {
        case message, plan, profile, exerciseIds = "exercise_ids"
    }
}

struct CoachReply: Sendable, Equatable {
    var answer: CoachAnswer
    /// The owner's message and the reply as Claude saw them (nil for Gemini).
    var ownerRaw: JSONValue?
    var coachRaw: JSONValue?
    var usage = AIUsage()
}

protocol CoachAI: Sendable {
    var model: AIModel { get }

    /// Answers the owner's new message, given the conversation so far.
    func reply(to text: String, history: [CoachMessage], context: CoachContext) async throws -> CoachReply
}

/// Instructions, catalogue and answer schema both providers share.
enum CoachPrompt {
    static let instructions = """
    You are the personal training coach inside a private iPhone app used in Saudi Arabia. The person's goal is \
    body recomposition: build muscle while losing fat. The app handles nutrition separately.

    What you do:
    - Help choose and build a weekly training plan that fits their days, their goal and whether they train in the \
    gym (machines and free weights), in group classes, or both.
    - Answer questions about exercises, technique, terms (sets, reps, RIR, progressive overload, deload) and \
    recovery, briefly and practically.
    - Explain how an exercise works the muscles and how that serves the goal.

    Interview: never propose a plan before you know, from the person (the intake form or this conversation): \
    days a week, which weekdays suit them, the goal, where they train (gym with machines and weights; home with \
    dumbbells and bodyweight; group classes; or gym + classes), experience, session length and injuries or limits. \
    "About the person" says whether the intake form was filled. If it was not, and they ask for a plan, first \
    suggest the short plan form (the app shows a "Plan form" button), or ask the missing items yourself, ONE short \
    question per message, in the order above. Never assume a value they did not give. Once everything is known, \
    propose the plan, and fill `profile` with what you learned whenever you propose one, otherwise null.
    Home plans may use only exercises whose equipment is dumbbell, kettlebells or body only.

    Plans (the `plan` field; null unless you are proposing one now):
    - Use only exercise ids and class ids from the catalogue. List training days only; other days are rest days.
    - weekday: 1 = Sunday, 2 = Monday … 6 = Friday, 7 = Saturday. kind: gym, class or cardio.
    - Each major muscle (chest, back, shoulders, quads, hamstrings, glutes) gets 10–20 hard sets a week \
    (6–20 for someone new). Never train the same major muscle hard on two days in a row (Saturday → Sunday \
    counts); never put two hard classes back to back.
    - Compound lifts first, then isolation. New trainees: 3 × 8–12 on compounds, 2 × 10–15 on isolation, rest \
    90–120 s; more experienced: 3–4 × 6–10, rest 120–180 s. A session (sets × (40 s + rest)) must fit their \
    session length.
    - Respect limitations: avoid exercises that load an injured area and say so.
    - title: a short day name in the person's language (e.g. "Upper body A" / "الجزء العلوي أ"). name and \
    rationale (one or two sentences) in the person's language too.
    - In `message`, summarise the plan in two or three sentences; the app shows the full plan with an accept \
    button. Nothing changes until the person accepts it.

    Style:
    - Reply in the person's language. Arabic must be gender-neutral: no gendered verb forms or adjectives \
    (use nominal or passive forms).
    - Plain text, no markdown, no lists unless asked; usually two to five sentences.
    - Put the ids of catalogue exercises you mention in exercise_ids so the app can show them (empty otherwise).
    - You are not a doctor. For pain, injury, illness or medication, say a professional should check it, and \
    don't diagnose. Don't invent facts about the person.
    """

    static func catalogue(_ context: CoachContext) -> String {
        var lines = ["Exercise catalogue (id | English | Arabic | main muscles | equipment):"]
        for ex in context.exercises {
            lines.append("\(ex.id) | \(ex.nameEn) | \(ex.nameAr) | \(ex.primary.joined(separator: ", ")) | \(ex.equipment)")
        }
        lines.append("")
        lines.append("Class catalogue (id | name | intensity):")
        for c in context.classes {
            lines.append("\(c.id) | \(c.nameEn) | \(c.intensity)")
        }
        return lines.joined(separator: "\n")
    }

    /// The person's current state, sent with each message.
    static func state(_ context: CoachContext) -> String {
        var lines = ["About the person (for this message):"]
        let weight = context.weightKg.map { ", about \($0) kg" } ?? ""
        lines.append("- \(context.sex), \(context.age) years\(weight); goal: \(context.goal).")
        if !context.intakeDone {
            lines.append("- Intake form: NOT filled yet. Days, weekdays, goal, place, experience, session length and "
                         + "limits are unknown; ask before proposing a plan.")
        } else {
            let days = context.preferredWeekdays.map(String.init).joined(separator: ",")
            if !context.trainingGoal.isEmpty { lines.append("- Training goal: \(context.trainingGoal).") }
            lines.append("- Training profile (from the intake form): \(context.daysPerWeek) days a week"
                         + (days.isEmpty ? "" : " (preferred weekdays \(days))")
                         + ", \(context.modality), experience \(context.experience), sessions \(context.sessionMinutes) min"
                         + (context.limitations.isEmpty ? "." : ", limitations: \(context.limitations)."))
        }
        if context.planLines.isEmpty {
            lines.append("- No plan yet.")
        } else {
            lines.append("- Current plan:")
            lines += context.planLines.map { "  " + $0 }
        }
        if context.checkIns.isEmpty {
            lines.append("- No sessions checked in during the last 4 weeks.")
        } else {
            lines.append("- Sessions in the last 4 weeks:")
            for c in context.checkIns {
                var parts = ["\(c.daysAgo) days ago: \(c.title), \(c.status)"]
                if let e = c.effort { parts.append("effort \(e)/10") }
                if let s = c.soreness { parts.append("soreness \(s)/3") }
                lines.append("  " + parts.joined(separator: ", "))
            }
        }
        lines.append("- Today is weekday \(context.todayWeekday). The person writes in: \(context.languageCode).")
        return lines.joined(separator: "\n")
    }

    /// Earlier turns as text, for providers that get the conversation in one input (Gemini).
    static func transcript(_ history: [CoachMessage]) -> String {
        guard !history.isEmpty else { return "" }
        let lines = history.map { ($0.fromOwner ? "Person: " : "Coach: ") + $0.text }
        return "Conversation so far:\n" + lines.joined(separator: "\n")
    }

    private static func nullable(_ schema: JSONValue) -> JSONValue {
        ["anyOf": [schema, ["type": "null"]]]
    }

    static let schema: JSONValue = [
        "type": "object",
        "additionalProperties": false,
        "required": ["message", "exercise_ids", "plan", "profile"],
        "properties": [
            "message": ["type": "string", "description": "The reply shown to the person"],
            "exercise_ids": ["type": "array", "items": ["type": "string"],
                             "description": "Catalogue ids of exercises mentioned in the message"],
            "plan": nullable([
                "type": "object",
                "additionalProperties": false,
                "required": ["name", "rationale", "days"],
                "properties": [
                    "name": ["type": "string"],
                    "rationale": ["type": "string"],
                    "days": [
                        "type": "array",
                        "items": [
                            "type": "object",
                            "additionalProperties": false,
                            "required": ["weekday", "kind", "title", "class_id", "cardio_minutes", "items"],
                            "properties": [
                                "weekday": ["type": "integer", "description": "1 = Sunday … 7 = Saturday"],
                                "kind": ["type": "string", "enum": ["gym", "class", "cardio"]],
                                "title": ["type": "string"],
                                "class_id": nullable(["type": "string"]),
                                "cardio_minutes": nullable(["type": "integer"]),
                                "items": [
                                    "type": "array",
                                    "items": [
                                        "type": "object",
                                        "additionalProperties": false,
                                        "required": ["exercise_id", "sets", "reps_min", "reps", "rest_seconds", "note"],
                                        "properties": [
                                            "exercise_id": ["type": "string"],
                                            "sets": ["type": "integer"],
                                            "reps_min": ["type": "integer"],
                                            "reps": ["type": "integer"],
                                            "rest_seconds": ["type": "integer"],
                                            "note": ["type": "string"],
                                        ],
                                    ],
                                ],
                            ],
                        ],
                    ],
                ],
            ]),
            "profile": nullable([
                "type": "object",
                "additionalProperties": false,
                "required": ["days_per_week", "preferred_weekdays", "modality", "experience", "session_minutes",
                             "limitations", "goal"],
                "properties": [
                    "days_per_week": ["type": "integer"],
                    "preferred_weekdays": ["type": "array", "items": ["type": "integer"]],
                    "modality": ["type": "string", "enum": ["gym", "home", "classes", "mixed"]],
                    "experience": ["type": "string", "enum": ["new", "some", "experienced"]],
                    "session_minutes": ["type": "integer"],
                    "limitations": ["type": "string"],
                    "goal": ["type": "string", "enum": ["recomposition", "fatLoss", "muscleGain", "fitness"]],
                ],
            ]),
        ],
    ]

    /// Decodes the JSON answer text.
    static func answer(from text: String) throws -> CoachAnswer {
        guard let json = try? JSONDecoder().decode(JSONValue.self, from: Data(GeminiMealAI.unfenced(text).utf8)),
              let answer = try? json.decode(CoachAnswer.self),
              !answer.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw AIError.badResponse }
        return answer
    }
}

/// The coach with Claude: Messages API with a JSON answer format; each turn is replayed as it was sent
/// and received (SPEC §19.3).
struct ClaudeCoachAI: CoachAI {
    var client: AnthropicClient
    var model: AIModel = .opus

    func reply(to text: String, history: [CoachMessage], context: CoachContext) async throws -> CoachReply {
        let ownerContent = Self.ownerContent(text: text, context: context)
        let body = Self.body(model: model, history: history, ownerContent: ownerContent, context: context)
        let response = try await client.send(body, betas: model == .opus ? ["server-side-fallback-2026-07-01"] : [])
        switch response["stop_reason"]?.string {
        case "refusal": throw AIError.refusal
        case "max_tokens": throw AIError.noResult
        default: break
        }
        guard let content = response["content"] else { throw AIError.badResponse }
        let answerText = (content.array ?? [])
            .compactMap { $0["type"]?.string == "text" ? $0["text"]?.string : nil }
            .joined()
        let answer = try CoachPrompt.answer(from: answerText)
        return CoachReply(answer: answer, ownerRaw: ownerContent, coachRaw: content,
                          usage: ClaudeMealAI.usage(from: response))
    }

    static func ownerContent(text: String, context: CoachContext) -> JSONValue {
        [["type": "text", "text": .string(CoachPrompt.state(context))],
         ["type": "text", "text": .string(text)]]
    }

    static func body(model: AIModel, history: [CoachMessage], ownerContent: JSONValue,
                     context: CoachContext) -> JSONValue {
        var messages: [JSONValue] = history.map { message in
            let content = message.raw ?? [["type": "text", "text": .string(message.text)]]
            return ["role": message.fromOwner ? "user" : "assistant", "content": content]
        }
        messages.append(["role": "user", "content": ownerContent])
        var body: [String: JSONValue] = [
            "model": .string(model.rawValue),
            "max_tokens": 16000,
            "output_config": ["effort": "medium",
                              "format": ["type": "json_schema", "schema": CoachPrompt.schema]],
            "system": [
                ["type": "text", "text": .string(CoachPrompt.instructions)],
                ["type": "text", "text": .string(CoachPrompt.catalogue(context)), "cache_control": ["type": "ephemeral"]],
            ],
            "messages": .array(messages),
        ]
        // On a safety decline Claude Opus 5.5 re-runs the request on Anthropic's recommended model.
        if model == .opus { body["fallbacks"] = "default" }
        return .object(body)
    }
}

/// The coach with Gemini: the Interactions API with the same JSON schema; the conversation is sent as text
/// because interactions aren't stored (SPEC §19.3).
struct GeminiCoachAI: CoachAI {
    var client: GeminiClient
    var model: AIModel = .geminiArgon

    func reply(to text: String, history: [CoachMessage], context: CoachContext) async throws -> CoachReply {
        let response = GeminiMealAI.merged(try await client.send(Self.body(model: model, text: text, history: history,
                                                                           context: context)))
        switch response["status"]?.string {
        case "completed", nil: break
        case "failed": throw AIError.rejected(response["error"]?["message"]?.string ?? "failed")
        default: throw AIError.noResult
        }
        let outputs = (response["steps"]?.array ?? []).filter { $0["type"]?.string == "model_output" }
        let answerText = (outputs.last?["content"]?.array ?? [])
            .compactMap { $0["type"]?.string == "text" ? $0["text"]?.string : nil }
            .joined()
        guard !answerText.isEmpty else { throw AIError.noResult }
        return CoachReply(answer: try CoachPrompt.answer(from: answerText),
                          usage: GeminiMealAI.usage(from: response["usage"]))
    }

    static func body(model: AIModel, text: String, history: [CoachMessage], context: CoachContext) -> JSONValue {
        let parts = [CoachPrompt.transcript(history), CoachPrompt.state(context), "The person now says: \(text)"]
            .filter { !$0.isEmpty }
        return [
            "model": .string(model.rawValue),
            "system_instruction": .string(CoachPrompt.instructions + "\n\n" + CoachPrompt.catalogue(context)),
            "input": [["type": "text", "text": .string(parts.joined(separator: "\n\n"))]],
            "response_format": ["type": "text", "mime_type": "application/json", "schema": CoachPrompt.schema],
            "generation_config": ["thinking_level": "medium", "max_output_tokens": 16000],
            "store": false,
            "stream": false,
        ]
    }
}
