import Testing
@testable import Lift

@Suite("IntentParser — SPEC §14")
struct IntentParserTests {
    @Test(arguments: [
        ("سجل وجبة الغداء", AssistantIntent.logMeal),
        ("أكلت فطور", .logMeal),
        ("log a meal", .logMeal),
        ("I ate lunch", .logMeal),
        ("كم باقي بروتين؟", .proteinLeft),
        ("how much protein is left", .proteinLeft),
        ("كم السعرات المتبقية", .caloriesLeft),
        ("calories left?", .caloriesLeft),
        ("وش آكل الحين؟", .suggestMeal),
        ("اقترح علي وجبة", .suggestMeal),
        ("what should I eat", .suggestMeal),
        ("خطواتي اليوم", .steps),
        ("show my steps", .steps),
        ("وزني", .weight),
        ("نتائجي", .results),
        ("show my progress", .results),
        ("التقرير اليومي", .diet),
        ("متابعة نظامي", .diet),
        ("الإعدادات", .settings),
        ("مرحبا", .unknown),
        ("", .unknown),
    ])
    func parses(text: String, expected: AssistantIntent) {
        #expect(IntentParser.parse(text) == expected)
    }

    /// The chat's example prompts (both languages) must reach the intent they promise.
    @Test(arguments: [
        ("How much protein is left?", AssistantIntent.proteinLeft),
        ("كم باقي من البروتين؟", .proteinLeft),
        ("How many calories are left?", .caloriesLeft),
        ("كم باقي من السعرات؟", .caloriesLeft),
        ("What should I eat?", .suggestMeal),
        ("ماذا آكل الآن؟", .suggestMeal),
    ])
    func chatExamples(text: String, expected: AssistantIntent) {
        #expect(IntentParser.parse(text) == expected)
    }

    @Test func weightWithNumberIsLogged() {
        #expect(IntentParser.parse("وزني اليوم 84.5") == .logWeight(kg: 84.5))
        #expect(IntentParser.parse("وزني ٨٤٫٥") == .logWeight(kg: 84.5))
        #expect(IntentParser.parse("my weight is 86") == .logWeight(kg: 86))
        #expect(IntentParser.parse("weight 5") == .weight)          // implausible → just open weight
    }

    @Test func digitConversion() {
        #expect(IntentParser.westernDigits("١٢٣٫٤") == "123.4")
        #expect(IntentParser.number(in: "about 7,5 kg") == 7.5)
        #expect(IntentParser.number(in: "no number") == nil)
    }
}
