import Foundation
import Testing
@testable import Lift

@Suite("AI value plausibility — SPEC §18.3")
struct PlausibilityTests {
    func check(_ kcal: Double, _ p: Double, _ c: Double, _ f: Double, grams: Double = 100) -> [ValueIssue] {
        ValuePlausibility.issues(per100g: Macros(kcal: kcal, protein: p, carbs: c, fat: f), grams: grams)
    }

    @Test func realFoodsPass() {
        #expect(check(165, 31, 0, 3.6).isEmpty)          // chicken breast
        #expect(check(884, 0, 0, 100).isEmpty)           // olive oil
        #expect(check(1, 0, 0.3, 0).isEmpty)             // tea
        #expect(check(387, 0, 100, 0).isEmpty)           // sugar
        #expect(check(165, 9, 19, 6, grams: 550).isEmpty) // large plate of kabsa
    }

    @Test func caloriesThatDoNotFitTheMacros() {
        #expect(check(120, 31, 0, 3.6) == [.kcalMismatch(stated: 120, fromMacros: 156)])
        // Small differences (fibre, rounding) are fine.
        #expect(check(150, 31, 0, 3.6).isEmpty)
    }

    @Test func impossibleValues() {
        #expect(check(950, 0, 0, 105).contains(.tooDense))
        #expect(check(400, 60, 50, 10).contains(.macrosOver100g))
        #expect(check(-5, 0, 0, 0).contains(.negative))
    }

    @Test func implausiblePortion() {
        #expect(check(165, 31, 0, 3.6, grams: 2500) == [.portionTooLarge(grams: 2500)])
    }
}
