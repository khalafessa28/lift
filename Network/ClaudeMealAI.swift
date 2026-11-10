import Foundation

/// Reads meals with Claude through the Messages API and a strict `record_meal` tool (SPEC §18.3).
struct ClaudeMealAI: MealAI {
    var client: AnthropicClient
    var model: AIModel = .opus
    var webSearch = true

    func read(text: String, photoJPEG: Data?, mode: MealAIMode, library: FoodLibrary, ownFoods: [AIOwnFood],
              now: Date, languageCode: String) async throws -> AIMealResult {
        var request = Self.body(model: model, webSearch: webSearch, text: text, photoJPEG: photoJPEG, mode: mode,
                                library: library, ownFoods: ownFoods, now: now, languageCode: languageCode)
        let betas = model == .opus ? ["server-side-fallback-2026-07-01"] : []
        var usage = AIUsage()
        // Server tools (web search) may pause a long turn; send it back to continue (max three times).
        for _ in 0..<3 {
            let response = try await client.send(request, betas: betas)
            usage = usage + Self.usage(from: response)
            switch response["stop_reason"]?.string {
            case "refusal":
                throw AIError.refusal
            case "pause_turn":
                guard case .object(var object) = request, case .array(var messages)? = object["messages"],
                      let content = response["content"] else { throw AIError.badResponse }
                messages.append(["role": "assistant", "content": content])
                object["messages"] = .array(messages)
                request = .object(object)
                continue
            default:
                var result = try Self.result(from: response)
                result.usage = usage
                return result
            }
        }
        throw AIError.noResult
    }

    /// The `record_meal` input from a response.
    static func result(from response: JSONValue) throws -> AIMealResult {
        for block in response["content"]?.array ?? [] {
            if block["type"]?.string == "tool_use", block["name"]?.string == "record_meal", let input = block["input"] {
                guard let result = try? input.decode(AIMealResult.self) else { throw AIError.badResponse }
                return result
            }
        }
        throw AIError.noResult
    }

    static func usage(from response: JSONValue) -> AIUsage {
        let u = response["usage"]
        func count(_ value: JSONValue?) -> Int { Int(value?.number ?? 0) }
        return AIUsage(input: count(u?["input_tokens"]), cacheWrite: count(u?["cache_creation_input_tokens"]),
                       cacheRead: count(u?["cache_read_input_tokens"]), output: count(u?["output_tokens"]),
                       searches: count(u?["server_tool_use"]?["web_search_requests"]))
    }

    // MARK: Request

    static let recordMealTool: JSONValue = [
        "name": "record_meal",
        "description": "Record every food of the person's meal with its amount and per-100 g values.",
        "strict": true,
        "input_schema": MealPrompt.schema,
    ]

    static func body(model: AIModel, webSearch: Bool, text: String, photoJPEG: Data?, mode: MealAIMode,
                     library: FoodLibrary, ownFoods: [AIOwnFood], now: Date, languageCode: String) -> JSONValue {
        var tools: [JSONValue] = []
        if webSearch {
            let type = model == .opus ? "web_search_20260209" : "web_search_20250305"
            tools.append(["type": .string(type), "name": "web_search", "max_uses": 3])
        }
        tools.append(recordMealTool)

        var content: [JSONValue] = []
        if let photoJPEG {
            content.append(["type": "image",
                            "source": ["type": "base64", "media_type": "image/jpeg",
                                       "data": .string(photoJPEG.base64EncodedString())]])
        }
        let prompt = MealPrompt.request(text: text, mode: mode, ownFoods: ownFoods, now: now, languageCode: languageCode)
        content.append(["type": "text", "text": .string(prompt)])

        var body: [String: JSONValue] = [
            "model": .string(model.rawValue),
            "max_tokens": 16000,
            "output_config": ["effort": "medium"],
            "system": [
                ["type": "text", "text": .string(MealPrompt.instructions(for: .anthropic))],
                ["type": "text", "text": .string(MealPrompt.catalogue(library)), "cache_control": ["type": "ephemeral"]],
            ],
            "tools": .array(tools),
            "tool_choice": ["type": "auto"],
            "messages": [["role": "user", "content": .array(content)]],
        ]
        // On a safety decline Claude Opus 5.5 re-runs the request on Anthropic's recommended model.
        if model == .opus { body["fallbacks"] = "default" }
        return .object(body)
    }
}
