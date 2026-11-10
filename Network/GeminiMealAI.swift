import Foundation

/// Reads meals with Gemini through the Interactions API, answering in the shared JSON schema (SPEC §18.3).
struct GeminiMealAI: MealAI {
    var client: GeminiClient
    var model: AIModel = .geminiArgon
    var webSearch = true

    func read(text: String, photoJPEG: Data?, mode: MealAIMode, library: FoodLibrary, ownFoods: [AIOwnFood],
              now: Date, languageCode: String) async throws -> AIMealResult {
        let body = Self.body(model: model, webSearch: webSearch, text: text, photoJPEG: photoJPEG, mode: mode,
                             library: library, ownFoods: ownFoods, now: now, languageCode: languageCode)
        return try Self.result(from: try await client.send(body))
    }

    static func body(model: AIModel, webSearch: Bool, text: String, photoJPEG: Data?, mode: MealAIMode,
                     library: FoodLibrary, ownFoods: [AIOwnFood], now: Date, languageCode: String) -> JSONValue {
        var input: [JSONValue] = []
        if let photoJPEG {
            input.append(["type": "image", "mime_type": "image/jpeg", "data": .string(photoJPEG.base64EncodedString())])
        }
        let prompt = MealPrompt.request(text: text, mode: mode, ownFoods: ownFoods, now: now, languageCode: languageCode)
        input.append(["type": "text", "text": .string(prompt)])

        var body: [String: JSONValue] = [
            "model": .string(model.rawValue),
            "system_instruction": .string(MealPrompt.instructions(for: .gemini) + "\n\n" + MealPrompt.catalogue(library)),
            "input": .array(input),
            "response_format": ["type": "text", "mime_type": "application/json", "schema": MealPrompt.schema],
            "generation_config": ["thinking_level": "medium", "max_output_tokens": 16000],
            // Google keeps interactions by default for paid projects; this app asks it not to.
            "store": false,
            "stream": false,
        ]
        if webSearch { body["tools"] = [["type": "google_search"]] }
        return .object(body)
    }

    /// The JSON answer from the interaction's final model output.
    static func result(from response: JSONValue) throws -> AIMealResult {
        let interaction = merged(response)
        switch interaction["status"]?.string {
        case "completed", nil: break
        case "failed": throw AIError.rejected(interaction["error"]?["message"]?.string ?? "failed")
        default: throw AIError.noResult
        }
        let outputs = (interaction["steps"]?.array ?? []).filter { $0["type"]?.string == "model_output" }
        let text = (outputs.last?["content"]?.array ?? [])
            .compactMap { $0["type"]?.string == "text" ? $0["text"]?.string : nil }
            .joined()
        guard !text.isEmpty else { throw AIError.noResult }
        guard let json = try? JSONDecoder().decode(JSONValue.self, from: Data(unfenced(text).utf8)),
              var result = try? json.decode(AIMealResult.self) else { throw AIError.badResponse }
        result.usage = usage(from: interaction["usage"])
        return result
    }

    /// The Interactions API wraps some replies in an array (its errors come as `[{"error": …}]`); an array
    /// is read as one interaction: the last status and usage, and every step in order.
    static func merged(_ response: JSONValue) -> JSONValue {
        guard let parts = response.array else { return response }
        var object: [String: JSONValue] = [:]
        var steps: [JSONValue] = []
        for part in parts {
            guard case .object(let fields) = part else { continue }
            for (key, value) in fields where key != "steps" { object[key] = value }
            steps += part["steps"]?.array ?? []
        }
        object["steps"] = .array(steps)
        return .object(object)
    }

    static func usage(from u: JSONValue?) -> AIUsage {
        func count(_ key: String) -> Int { Int(u?[key]?.number ?? 0) }
        let cached = count("total_cached_tokens")
        return AIUsage(input: max(0, count("total_input_tokens") - cached) + count("total_tool_use_tokens"),
                       cacheRead: cached,
                       output: count("total_output_tokens") + count("total_thought_tokens"),
                       searches: count("grounding_tool_count"))
    }

    /// Drops a ```json fence, in case the model wraps its answer in one.
    static func unfenced(_ text: String) -> String {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.hasPrefix("```") else { return t }
        if let newline = t.firstIndex(of: "\n") { t = String(t[t.index(after: newline)...]) }
        if t.hasSuffix("```") { t = String(t.dropLast(3)) }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
