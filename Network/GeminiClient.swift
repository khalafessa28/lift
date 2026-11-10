import Foundation

/// Google's Gemini Interactions API over raw HTTP (SPEC §18.3).
struct GeminiClient: Sendable {
    static let endpoint = URL(string: "https://generativelanguage.googleapis.com/v1beta/interactions")!
    static let apiRevision = "2026-05-20"

    var apiKey: String
    var session: URLSession = .shared
    var timeout: TimeInterval = 120

    /// Creates one interaction and waits for it; retries once on rate limits, overload and server errors.
    func send(_ body: JSONValue) async throws -> JSONValue {
        guard !apiKey.isEmpty else { throw AIError.noKey }
        var request = URLRequest(url: Self.endpoint, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.setValue(Self.apiRevision, forHTTPHeaderField: "Api-Revision")
        request.httpBody = try JSONEncoder().encode(body)
        return try await AIHTTP.send(request, session: session, overloadedStatuses: [503], isKeyRejected: Self.isKeyRejected)
    }

    /// Google answers a wrong key with 400 INVALID_ARGUMENT and reason API_KEY_INVALID, not 401.
    static func isKeyRejected(status: Int, error: JSONValue?) -> Bool {
        if status == 401 || status == 403 { return true }
        guard status == 400, let error else { return false }
        let reasons = (error["details"]?.array ?? []).compactMap { $0["reason"]?.string }
        return reasons.contains("API_KEY_INVALID") || error["message"]?.string?.contains("API key not valid") == true
    }
}
