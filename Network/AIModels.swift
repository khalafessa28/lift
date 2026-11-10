import Foundation

/// The AI services the owner can use for meal capture, each with its own key (SPEC §18.3).
enum AIProvider: String, CaseIterable, Sendable, Identifiable {
    case anthropic
    case gemini

    var id: String { rawValue }

    /// Brand name, the same in both languages.
    var name: String {
        switch self {
        case .anthropic: "Claude"
        case .gemini: "Gemini"
        }
    }

    var models: [AIModel] { AIModel.allCases.filter { $0.provider == self } }
    var defaultModel: AIModel { self == .anthropic ? .opus : .geminiArgon }
}

/// The models the owner can pick in Settings (SPEC §18.3).
enum AIModel: String, CaseIterable, Sendable, Identifiable {
    case opus = "claude-opus-5-5"
    case haiku = "claude-haiku-5-5"
    case geminiArgon = "gemini-4-argon"
    case geminiFlash = "gemini-3.8-flash"

    var id: String { rawValue }

    var provider: AIProvider {
        switch self {
        case .opus, .haiku: .anthropic
        case .geminiArgon, .geminiFlash: .gemini
        }
    }

    /// Product name, the same in both languages.
    var name: String {
        switch self {
        case .opus: "Claude Opus 5.5"
        case .haiku: "Claude Haiku 5.5"
        case .geminiArgon: "Gemini 4 Argon"
        case .geminiFlash: "Gemini 3.8 Flash"
        }
    }

    /// The more accurate, dearer model of its provider.
    var isFlagship: Bool { self == .opus || self == .geminiArgon }

    /// List prices in US dollars per million tokens (checked 2026-11-10), for the comparison estimate.
    /// Gemini's announced rises are applied from their dates.
    func price(on date: Date) -> AIPrice {
        switch self {
        case .opus:
            AIPrice(input: 4, output: 20, cacheRead: 0.4, cacheWrite: 5, perSearch: 0.01)
        case .haiku:
            AIPrice(input: 0.10, output: 0.50, cacheRead: 0.01, cacheWrite: 0.125, perSearch: 0.01)
        case .geminiArgon:
            date < Self.utc(2026, 12, 1)
                ? AIPrice(input: 2, output: 10, cacheRead: 0.10, cacheWrite: 2, perSearch: 0.014)
                : AIPrice(input: 4, output: 20, cacheRead: 0.20, cacheWrite: 4, perSearch: 0.014)
        case .geminiFlash:
            date < Self.utc(2027, 1, 1)
                ? AIPrice(input: 0.75, output: 3.75, cacheRead: 0.075, cacheWrite: 0.75, perSearch: 0.014)
                : AIPrice(input: 1.50, output: 7.50, cacheRead: 0.15, cacheWrite: 1.50, perSearch: 0.014)
        }
    }

    private static func utc(_ year: Int, _ month: Int, _ day: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }
}

/// Dollars per million tokens, and per web search.
struct AIPrice: Sendable, Equatable {
    var input: Double
    var output: Double
    var cacheRead: Double
    var cacheWrite: Double
    var perSearch: Double
}

/// Tokens and searches one reading used, to estimate its cost.
struct AIUsage: Sendable, Equatable {
    /// Input billed at the full price (tool results included).
    var input = 0
    var cacheWrite = 0
    var cacheRead = 0
    /// Output, thinking included.
    var output = 0
    var searches = 0

    static func + (a: AIUsage, b: AIUsage) -> AIUsage {
        AIUsage(input: a.input + b.input, cacheWrite: a.cacheWrite + b.cacheWrite, cacheRead: a.cacheRead + b.cacheRead,
                output: a.output + b.output, searches: a.searches + b.searches)
    }

    /// Estimated cost in US dollars (free monthly allowances aren't counted).
    func cost(_ price: AIPrice) -> Double {
        let tokens = Double(input) * price.input + Double(cacheWrite) * price.cacheWrite
            + Double(cacheRead) * price.cacheRead + Double(output) * price.output
        return tokens / 1_000_000 + Double(searches) * price.perSearch
    }
}
