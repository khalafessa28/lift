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
    /// The service refused the request itself (a 4xx other than the key); carries its message.
    case rejected(String)
    case server(status: Int)
    case badResponse
}

/// The HTTP round trip both AI clients share: one retry on rate limits and server errors, and the
/// error mapping (SPEC §18.3).
enum AIHTTP {
    static func send(_ request: URLRequest, session: URLSession, overloadedStatuses: Set<Int>,
                     isKeyRejected: (_ status: Int, _ error: JSONValue?) -> Bool) async throws -> JSONValue {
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
            let http = response as? HTTPURLResponse
            let status = http?.statusCode ?? 0
            if status == 200 {
                guard let json = try? JSONDecoder().decode(JSONValue.self, from: data) else { throw AIError.badResponse }
                return json
            }
            let error = errorObject(data)
            if isKeyRejected(status, error) { throw AIError.unauthorized }
            switch status {
            case 429, 500...599:
                if attempt < 2 {
                    let wait = http?.value(forHTTPHeaderField: "retry-after").flatMap(Double.init) ?? 2
                    try await Task.sleep(for: .seconds(min(wait, 8)))
                    continue
                }
                if status == 429 { throw AIError.rateLimited }
                throw overloadedStatuses.contains(status) ? AIError.overloaded : AIError.server(status: status)
            case 400...499:
                throw AIError.rejected(error?["message"]?.string ?? "HTTP \(status)")
            default:
                throw AIError.server(status: status)
            }
        }
    }

    /// The `error` object of an error reply: `{"error": {…}}`, or `[{"error": {…}}]` as Gemini's
    /// Interactions API sends it.
    static func errorObject(_ data: Data) -> JSONValue? {
        let body = try? JSONDecoder().decode(JSONValue.self, from: data)
        return body?["error"] ?? body?.array?.first?["error"]
    }
}
