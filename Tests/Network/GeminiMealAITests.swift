import Foundation
import Testing
@testable import Lift

@Suite("Gemini request and answer — SPEC §18.3")
struct GeminiMealAITests {
    let library = try! FoodLibrary.loadBundled()

    @Test func requestSharesInstructionsSchemaAndCatalogue() throws {
        let body = GeminiMealAI.body(model: .geminiArgon, webSearch: true, text: "مطبق لحم", photoJPEG: Data([1, 2, 3]),
                                     mode: .meal, library: library, ownFoods: [], now: .now, languageCode: "Arabic")
        #expect(body["model"]?.string == "gemini-4-argon")
        #expect(body["store"] == .bool(false))                      // not kept on Google's servers
        #expect(body["tools"]?.array?.first?["type"]?.string == "google_search")
        #expect(body["response_format"]?["mime_type"]?.string == "application/json")
        #expect(body["response_format"]?["schema"] == MealPrompt.schema)
        #expect(body["generation_config"]?["thinking_level"]?.string == "medium")
        #expect(body["temperature"] == nil)                         // removed from current Gemini models
        #expect(body["stream"] == .bool(false))
        let system = try #require(body["system_instruction"]?.string)
        #expect(system.contains("chicken-kabsa | Chicken kabsa"))
        #expect(system.contains("JSON object"))
        #expect(!system.contains("record_meal"))
        let input = try #require(body["input"]?.array)
        #expect(input.first?["type"]?.string == "image")
        #expect(input.first?["mime_type"]?.string == "image/jpeg")
        #expect(input.first?["data"]?.string == "AQID")
        #expect(input.last?["text"]?.string?.contains("What was eaten: مطبق لحم") == true)
    }

    @Test func noSearchAndLabelMode() {
        let body = GeminiMealAI.body(model: .geminiFlash, webSearch: false, text: "", photoJPEG: Data([1]), mode: .label,
                                     library: library, ownFoods: [], now: .now, languageCode: "English")
        #expect(body["model"]?.string == "gemini-3.8-flash")
        #expect(body["tools"] == nil)
        #expect(body["input"]?.array?.last?["text"]?.string?.contains("nutrition facts label") == true)
    }

    @Test func readsTheFinalModelOutput() throws {
        let answer = #"{"items":[{"name_en":"Karak tea","name_ar":"شاي كرك","food_id":"karak-tea","quantity":2,"unit_en":"cup","unit_ar":"كوب","grams_per_unit":150,"per_100g":{"kcal":60,"protein":2,"carbs":9,"fat":2},"source":"catalogue","note":"catalogue"}],"slot":null,"question":null}"#
        let interaction: JSONValue = [
            "id": "i1", "status": "completed",
            "steps": [
                ["type": "thought", "content": [["type": "text", "text": "thinking"]]],
                ["type": "google_search_call"],
                ["type": "model_output", "content": [["type": "text", "text": .string("```json\n" + answer + "\n```")]]],
            ],
            "usage": ["total_input_tokens": 30000, "total_cached_tokens": 20000, "total_output_tokens": 400,
                      "total_thought_tokens": 600, "total_tool_use_tokens": 1000, "grounding_tool_count": 1],
        ]
        let result = try GeminiMealAI.result(from: interaction)
        #expect(result.items.map(\.foodId) == ["karak-tea"])
        #expect(result.items[0].quantity == 2)
        #expect(result.slot == nil)
        #expect(result.usage == AIUsage(input: 11000, cacheRead: 20000, output: 1000, searches: 1))
        // The same interaction wrapped in an array reads the same.
        #expect(try GeminiMealAI.result(from: [interaction]).items == result.items)
    }

    @Test func failedOrEmptyInteractions() throws {
        #expect(throws: AIError.rejected("User location is not supported")) {
            try GeminiMealAI.result(from: ["status": "failed", "error": ["message": "User location is not supported"]])
        }
        #expect(throws: AIError.noResult) {
            try GeminiMealAI.result(from: ["status": "completed", "steps": [["type": "thought"]]])
        }
        #expect(throws: AIError.badResponse) {
            try GeminiMealAI.result(from: ["status": "completed",
                                           "steps": [["type": "model_output", "content": [["type": "text", "text": "not json"]]]]])
        }
    }

    @Test func wrongKeyIsAKeyError() {
        let invalid: JSONValue = ["code": 400, "message": "API key not valid. Please pass a valid API key.",
                                  "status": "INVALID_ARGUMENT",
                                  "details": [["@type": "type.googleapis.com/google.rpc.ErrorInfo", "reason": "API_KEY_INVALID"]]]
        #expect(GeminiClient.isKeyRejected(status: 400, error: invalid))
        // The Interactions API wraps its error reply in an array (seen live, 2026-11-10).
        let wrapped = #"[{"error": {"code": 400, "message": "API key not valid. Please pass a valid API key.", "status": "INVALID_ARGUMENT", "details": [{"reason": "API_KEY_INVALID"}]}}]"#
        #expect(GeminiClient.isKeyRejected(status: 400, error: AIHTTP.errorObject(Data(wrapped.utf8))))
        #expect(AIHTTP.errorObject(Data(#"{"type":"error","error":{"message":"x"}}"#.utf8))?["message"]?.string == "x")
        #expect(GeminiClient.isKeyRejected(status: 403, error: nil))
        #expect(!GeminiClient.isKeyRejected(status: 400, error: ["message": "Invalid schema"]))
    }
}

@Suite("AI providers and cost — SPEC §18.3")
struct AIProviderTests {
    @Test func modelsBelongToTheirProvider() {
        #expect(AIProvider.anthropic.models == [.opus, .haiku])
        #expect(AIProvider.gemini.models == [.geminiArgon, .geminiFlash])
        #expect(AIModel.allCases.filter(\.isFlagship) == [.opus, .geminiArgon])
    }

    @Test func profileKeepsAModelPerProvider() {
        let profile = UserProfile()
        #expect(profile.aiProvider == .anthropic)
        #expect(profile.aiModel == .opus)
        profile.aiModel = .geminiFlash
        #expect(profile.aiProvider == .gemini)
        #expect(profile.geminiModel == .geminiFlash)
        #expect(profile.claudeModel == .opus)                    // untouched
        profile.claudeModel = .geminiArgon                      // wrong provider: ignored
        #expect(profile.claudeModel == .opus)
        profile.aiProvider = .anthropic
        #expect(profile.aiModel == .opus)
    }

    @Test func costEstimate() {
        let usage = AIUsage(input: 1_000_000, cacheWrite: 0, cacheRead: 1_000_000, output: 100_000, searches: 2)
        let opus = usage.cost(AIModel.opus.price(on: .now))
        #expect(abs(opus - (4 + 0.4 + 2 + 0.02)) < 1e-9)
        let gregorian = Calendar(identifier: .gregorian)
        let november = gregorian.date(from: DateComponents(timeZone: .gmt, year: 2026, month: 11, day: 15))!
        let december = gregorian.date(from: DateComponents(timeZone: .gmt, year: 2026, month: 12, day: 15))!
        #expect(AIModel.geminiArgon.price(on: november).input == 2)
        #expect(AIModel.geminiArgon.price(on: december).input == 4)
        #expect((AIUsage(input: 1) + AIUsage(output: 2)) == AIUsage(input: 1, output: 2))
    }
}
