import Foundation

/// Why an AI request didn't produce a result. The UI turns these into short messages.
enum AIError: Error, Equatable, Sendable {
    case noKey
    case offline
    case unauthorized
    case rateLimited
    case overloaded
    case refusal
    case noResult
    case server(status: Int)
    case badResponse
}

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

        var attempt = 0
        while true {
            attempt += 1
            let data: Data
            let response: URLResponse
            do {
                (data, response) = try await session.data(for: request)
            } catch let error as URLError where [.notConnectedToInternet, .networkConnectionLost, .timedOut,
                                                 .cannotFindHost, .cannotConnectToHost, .dataNotAllowed]
                .contains(error.code) {
                throw AIError.offline
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            switch status {
            case 200:
                guard let json = try? JSONDecoder().decode(JSONValue.self, from: data) else { throw AIError.badResponse }
                return json
            case 401, 403:
                throw AIError.unauthorized
            case 429, 500...599:
                if attempt < 2 {
                    let wait = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "retry-after")
                        .flatMap(Double.init) ?? 2
                    try await Task.sleep(for: .seconds(min(wait, 8)))
                    continue
                }
                throw status == 429 ? AIError.rateLimited : status == 529 ? AIError.overloaded : AIError.server(status: status)
            default:
                throw AIError.server(status: status)
            }
        }
    }
}
