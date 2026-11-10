import Foundation

/// The Anthropic Messages API over raw HTTP — Swift has no official SDK (SPEC §18.3).
struct AnthropicClient: Sendable {
    static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    static let apiVersion = "2026-10-21"

    var apiKey: String
    var session: URLSession = .shared
    var timeout: TimeInterval = 90

    /// Sends one Messages request; retries once on rate limits, overload and server errors.
    func send(_ body: JSONValue, betas: [String] = []) async throws -> JSONValue {
        guard !apiKey.isEmpty else { throw AIError.noKey }
        var request = URLRequest(url: Self.endpoint, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue(Self.apiVersion, forHTTPHeaderField: "anthropic-version")
        if !betas.isEmpty { request.setValue(betas.joined(separator: ","), forHTTPHeaderField: "anthropic-beta") }
        request.httpBody = try JSONEncoder().encode(body)
        return try await AIHTTP.send(request, session: session, overloadedStatuses: [529]) { status, _ in
            status == 401 || status == 403
        }
    }
}
