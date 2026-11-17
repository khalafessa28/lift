import Foundation
import Testing
@testable import Lift

/// The owner's real phrases (2026-11-17) with the answer a correct reader gives (SPEC §10.2 accuracy test,
/// docs/reports/rebuild-plan.md). Unlike `EverydayPhraseTests`, cases may still fail: the suite reports a score
/// and only checks it never drops below the last measured one. Raise `baseline` as the rebuild fixes cases.
@Suite("Golden meals — owner's phrases, SPEC §10.2")
struct GoldenMealTests {
    struct Case: Sendable {
        var text: String
        /// Library ids in order; nil = no library food fits, so it must stay unmatched (AI / barcode), not guessed.
        var foods: [String?]
        /// Expected grams per item when the amount is known; nil = not checked yet.
        var grams: [Double]? = nil
        /// Expected `amountAssumed` per item (no amount said → the app asks).
        var assumed: [Bool]? = nil
        /// Protein the item must carry, when the phrase gives it ("protein shake 40 g").
        var protein: Double? = nil
        var why: String = ""
    }

    static let cases: [Case] = [
        .init(text: "كبسة دجاج", foods: ["chicken-kabsa"], assumed: [true]),
        .init(text: "شاي مع سكر نبات", foods: ["tea-sugar"], assumed: [true],
              why: "rock sugar in tea is tea with sugar, one drink"),
        .init(text: "بريد بر بشريحتين رومي مدخن وشريحة جبن",
              foods: ["brown-toast", "turkey-smoked", "cheese-slices"], grams: [64, 40, 21],
              why: "whole-wheat bread (2 slices), 2 thin slices of smoked turkey, 1 cheese slice"),
        .init(text: "خبز شوفان مع بيضتين مسلوقه", foods: ["oat-bread", "egg-boiled"], grams: [54, 100],
              assumed: [true, false], why: "oat bread is not in the library yet"),
        .init(text: "مشروب غازي دايت", foods: ["diet-cola"], grams: [330], assumed: [true]),
        .init(text: "كرك", foods: ["karak-tea"], grams: [150], assumed: [true]),
        .init(text: "كوب قهوه سوده", foods: ["coffee-black"], grams: [240],
              why: "black filter coffee ≈ 2 kcal a cup; not Arabic coffee, not a latte"),
        .init(text: "بطاطس مشوي", foods: ["potato-baked"], assumed: [true], why: "baked, not boiled or fried"),
        .init(text: "دجاج مشوي", foods: ["chicken-roasted-skin"], assumed: [true]),
        .init(text: "رز مع سمك مقلي", foods: ["rice-white", "fish-fried"], assumed: [true, true],
              why: "fried fish is not in the library yet"),
        .init(text: "سندويش بر بنات بتر", foods: ["brown-toast", "peanut-butter"], grams: [64, 32],
              why: "\"بنات بتر\" is peanut butter; whole-wheat bread, 2 tbsp"),
        .init(text: "حبتين بيض مسلوقه", foods: ["egg-boiled"], grams: [100]),
        .init(text: "مشروب بروتين ٤٠ غرام", foods: ["protein-shake-rtd"], protein: 40,
              why: "40 g is the protein in the drink, not its weight"),
        .init(text: "كوكيز جالكسي بني", foods: [nil], why: "branded: label/barcode or AI, never a local guess"),
        .init(text: "حلا كيك", foods: ["cake-slice"], assumed: [true]),
    ]

    static let library = try! FoodLibrary.loadBundled()
    static let matcher = MealMatcher(library: library)

    /// Cases fully right at the last measurement (2026-11-17, before the rebuild).
    static let baseline = 6

    static func check(_ c: Case) -> [String] {
        let items = matcher.match(c.text).items
        var problems: [String] = []
        let got = items.map { $0.food?.ref }
        let want = c.foods.map { $0.map { "lib:\($0)" } }
        if got != want { problems.append("foods \(got.map { $0 ?? "—" }) ≠ \(want.map { $0 ?? "—" })") }
        if let grams = c.grams, items.map({ $0.grams.rounded() }) != grams {
            problems.append("grams \(items.map { $0.grams.rounded() }) ≠ \(grams)")
        }
        if let assumed = c.assumed, items.map(\.amountAssumed) != assumed {
            problems.append("asks \(items.map(\.amountAssumed)) ≠ \(assumed)")
        }
        if let protein = c.protein {
            let p = items.compactMap(\.macros?.protein).reduce(0, +)
            if abs(p - protein) > 3 { problems.append("protein \(Int(p.rounded())) g ≠ \(Int(protein)) g") }
        }
        return problems
    }

    @Test func scoreNeverDrops() {
        var right = 0
        var lines: [String] = []
        for c in Self.cases {
            let problems = Self.check(c)
            if problems.isEmpty { right += 1 }
            let kcal = Self.matcher.match(c.text).items.compactMap(\.macros?.kcal).reduce(0, +)
            lines.append("\(problems.isEmpty ? "✓" : "✗") \(c.text) — \(Int(kcal.rounded())) kcal"
                         + (problems.isEmpty ? "" : " — " + problems.joined(separator: "; ")))
        }
        let report = "GOLDEN \(right)/\(Self.cases.count)\n" + lines.joined(separator: "\n")
        // A known issue carries the report into the test output without failing the run.
        if right < Self.cases.count { withKnownIssue { Issue.record(Comment(rawValue: report)) } }
        #expect(right >= Self.baseline, "golden score dropped: \(right) < \(Self.baseline)")
    }
}
