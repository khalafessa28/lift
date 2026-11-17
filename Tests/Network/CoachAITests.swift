import Foundation
import SwiftData
import Testing
@testable import Lift

@Suite("Coach AI request, answer and privacy — SPEC §19.3")
struct CoachAITests {
    static let context = CoachContext(
        sex: "male", age: 30, weightKg: 85, goal: "recomposition", daysPerWeek: 3, preferredWeekdays: [1, 3, 5],
        modality: "gym", experience: "new", sessionMinutes: 60, limitations: "", hasPlan: false, planLines: [],
        checkIns: [.init(daysAgo: 2, title: "Full body A", status: "done", effort: 7, soreness: 1)],
        exercises: [.init(id: "Leg_Press", nameEn: "Leg press", nameAr: "مكبس الأرجل", primary: ["quadriceps"],
                          equipment: "machine")],
        classes: [.init(id: "spinning", nameEn: "Spinning", intensity: "hard")],
        todayWeekday: 3, languageCode: "ar")

    static let answerJSON = """
    {"message":"خطة من ثلاثة أيام.","exercise_ids":["Leg_Press"],
     "plan":{"name":"الجسم كامل","rationale":"ثلاثة أيام.","days":[
       {"weekday":1,"kind":"gym","title":"أ","class_id":null,"cardio_minutes":null,
        "items":[{"exercise_id":"Leg_Press","sets":3,"reps_min":8,"reps":12,"rest_seconds":120,"note":""}]},
       {"weekday":3,"kind":"class","title":"سبينينغ","class_id":"spinning","cardio_minutes":null,"items":[]}]},
     "profile":{"days_per_week":2,"preferred_weekdays":[1,3],"modality":"mixed","experience":"new",
                "session_minutes":60,"limitations":""}}
    """

    @Test func claudeRequestUsesJSONFormatCachingAndFallback() throws {
        let owner = ClaudeCoachAI.ownerContent(text: "أبي خطة", context: Self.context)
        let body = ClaudeCoachAI.body(model: .opus, history: [], ownerContent: owner, context: Self.context)
        #expect(body["model"]?.string == "claude-opus-5-5")
        #expect(body["fallbacks"]?.string == "default")
        #expect(body["thinking"] == nil)
        #expect(body["tools"] == nil)
        #expect(body["output_config"]?["format"]?["type"]?.string == "json_schema")
        #expect(body["output_config"]?["effort"]?.string == "medium")
        let system = try #require(body["system"]?.array)
        #expect(system[1]["cache_control"]?["type"]?.string == "ephemeral")
        #expect(system[1]["text"]?.string?.contains("Leg_Press | Leg press | مكبس الأرجل") == true)
        let content = try #require(body["messages"]?.array?.last?["content"]?.array)
        #expect(content[0]["text"]?.string?.contains("85 kg") == true)
        #expect(content[1]["text"]?.string == "أبي خطة")
        let haiku = ClaudeCoachAI.body(model: .haiku, history: [], ownerContent: owner, context: Self.context)
        #expect(haiku["fallbacks"] == nil)
    }

    /// Earlier turns go back exactly as they were sent and received (append-only history).
    @Test func claudeReplaysEarlierTurnsUnchanged() throws {
        let sent: JSONValue = [["type": "text", "text": "state"], ["type": "text", "text": "hi"]]
        let received: JSONValue = [["type": "thinking", "thinking": "", "signature": "abc"],
                                   ["type": "text", "text": "{\"message\":\"hello\"}"]]
        let history = [CoachMessage(fromOwner: true, text: "hi", raw: sent),
                       CoachMessage(fromOwner: false, text: "hello", raw: received)]
        let owner = ClaudeCoachAI.ownerContent(text: "next", context: Self.context)
        let messages = try #require(ClaudeCoachAI.body(model: .opus, history: history, ownerContent: owner,
                                                       context: Self.context)["messages"]?.array)
        #expect(messages.count == 3)
        #expect(messages[0]["content"] == sent)
        #expect(messages[1]["role"]?.string == "assistant")
        #expect(messages[1]["content"] == received)
        // A turn without raw content (e.g. from Gemini) is sent as its text.
        let mixed = [CoachMessage(fromOwner: false, text: "from gemini", raw: nil)]
        let m2 = try #require(ClaudeCoachAI.body(model: .opus, history: mixed, ownerContent: owner,
                                                 context: Self.context)["messages"]?.array)
        #expect(m2[0]["content"]?.array?.first?["text"]?.string == "from gemini")
    }

    @Test func geminiRequestCarriesTranscriptStateAndSchema() throws {
        let history = [CoachMessage(fromOwner: true, text: "hi", raw: nil),
                       CoachMessage(fromOwner: false, text: "how many days?", raw: nil)]
        let body = GeminiCoachAI.body(model: .geminiArgon, text: "3", history: history, context: Self.context)
        #expect(body["store"] == .bool(false))
        #expect(body["response_format"]?["schema"] == CoachPrompt.schema)
        let input = try #require(body["input"]?.array?.first?["text"]?.string)
        #expect(input.contains("Person: hi\nCoach: how many days?"))
        #expect(input.contains("The person now says: 3"))
        #expect(body["system_instruction"]?.string?.contains("spinning | Spinning | hard") == true)
    }

    @Test func decodesTheAnswerAndPlan() throws {
        let answer = try CoachPrompt.answer(from: Self.answerJSON)
        #expect(answer.exerciseIds == ["Leg_Press"])
        #expect(answer.profile?.modality == "mixed")
        let draft = try #require(answer.plan).draft(model: .opus)
        #expect(draft.source == .ai)
        #expect(draft.aiModel == "claude-opus-5-5")
        #expect(draft.days.map(\.kind) == [.gym, .class])
        #expect(draft.days[0].items[0] == .init(exerciseId: "Leg_Press", sets: 3, repsMin: 8, reps: 12, restSeconds: 120))
        #expect(draft.days[1].classId == "spinning")
    }

    @Test func emptyOrBrokenAnswersAreRejected() {
        #expect(throws: AIError.badResponse) { try CoachPrompt.answer(from: "not json") }
        #expect(throws: AIError.badResponse) {
            try CoachPrompt.answer(from: #"{"message":"  ","exercise_ids":[],"plan":null,"profile":null}"#)
        }
    }

    @Test func stateDescribesPlanAndCheckIns() {
        var context = Self.context
        context.planLines = ["weekday 1 gym fullBodyA: Leg_Press 3×8–12"]
        context.hasPlan = true
        let state = CoachPrompt.state(context)
        #expect(state.contains("Current plan:"))
        #expect(state.contains("weekday 1 gym fullBodyA"))
        #expect(state.contains("2 days ago: Full body A, done, effort 7/10, soreness 1/3"))
    }

    /// Before the intake form, the defaults are not sent as answers and the coach is told to ask.
    @Test func intakeNotFilledHidesDefaultsAndAsks() {
        var context = Self.context
        context.intakeDone = false
        let state = CoachPrompt.state(context)
        #expect(state.contains("Intake form: NOT filled yet"))
        #expect(!state.contains("days a week (preferred"))
        #expect(!state.contains("Training profile"))
        #expect(CoachPrompt.instructions.contains("never propose a plan before you know"))

        context.intakeDone = true
        context.trainingGoal = "fatLoss"
        let filled = CoachPrompt.state(context)
        #expect(filled.contains("Training profile (from the intake form)"))
        #expect(filled.contains("Training goal: fatLoss."))
    }
}

/// What the app sends: never the diary, Health data or the owner's name (SPEC §19.3).
@MainActor
@Suite("Coach context privacy")
struct CoachContextPrivacyTests {
    @Test func contextHoldsNoDiaryOrName() throws {
        let container = try Persistence.makeContainer(inMemory: true)
        let nutrition = NutritionRepository(context: container.mainContext)
        let training = TrainingRepository(context: container.mainContext)
        let profile = nutrition.profile()
        profile.name = "Khalid"
        nutrition.quickAdd(title: "Secret kabsa", protein: 40, carbs: 90, fat: 30, slot: .lunch, date: .now)
        nutrition.logWeight(kg: 84.6, date: .now)
        training.save(StarterPlans.plan(for: .init(daysPerWeek: 3, modality: .gym, experience: .new),
                                        catalog: try ExerciseLibrary.loadBundled().catalog).draft)
        let library = try ExerciseLibrary.loadBundled()
        let context = CoachContextBuilder(nutrition: nutrition, training: training, library: library)
            .context(languageCode: "en")
        #expect(context.weightKg == 85)
        #expect(context.hasPlan)
        #expect(context.planLines.count == 3)
        let sent = CoachPrompt.state(context) + CoachPrompt.catalogue(context)
        #expect(!sent.contains("Khalid"))
        #expect(!sent.contains("kabsa"))
        #expect(!sent.contains("84.6"))
    }
}

@MainActor
@Suite("Accepting a coach plan")
struct CoachAcceptTests {
    @Test func unknownExercisesAndClassesAreLeftOut() throws {
        let library = try ExerciseLibrary.loadBundled()
        let draft = PlanDraft(name: "x", source: .ai, days: [
            .init(weekday: 9, kind: .gym, items: [.init(exerciseId: "Leg_Press", sets: 3, repsMin: 8, reps: 12, restSeconds: 90),
                                                  .init(exerciseId: "Made_Up", sets: 3, repsMin: 8, reps: 12, restSeconds: 90)]),
            .init(weekday: 2, kind: .gym, items: [.init(exerciseId: "Made_Up", sets: 3, repsMin: 8, reps: 12, restSeconds: 90)]),
            .init(weekday: 3, kind: .class, classId: "trampoline"),
            .init(weekday: 4, kind: .class, classId: "yoga"),
        ])
        let clean = CoachChatModel.sanitized(draft, library: library)
        #expect(clean.days.map(\.weekday) == [7, 4])
        #expect(clean.days[0].items.map(\.exerciseId) == ["Leg_Press"])
    }

    @Test func learnedProfileIsSavedWithinBounds() throws {
        let container = try Persistence.makeContainer(inMemory: true)
        let profile = TrainingRepository(context: container.mainContext).profile()
        CoachChatModel.apply(.init(daysPerWeek: 9, preferredWeekdays: [1, 3], modality: "mixed", experience: "bogus",
                                   sessionMinutes: 5, limitations: "knee"), to: profile)
        #expect(profile.daysPerWeek == 7)
        #expect(profile.modality == .mixed)
        #expect(profile.experience == .new)
        #expect(profile.sessionMinutes == 15)
        #expect(profile.limitations == "knee")
    }
}
