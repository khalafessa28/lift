import Foundation
import Testing
@testable import Lift

@Suite("FoodPreferences — SPEC §16")
struct FoodPreferencesTests {
    @Test func allergensAndDislikesBlockSuggestions() {
        let prefs = FoodPreferences(allergens: [.milk, .peanut], disliked: ["lib:liver-fried"], favorites: [])
        #expect(prefs.conflicts([.milk, .gluten]) == [.milk])
        #expect(!prefs.allowsSuggesting(ref: "lib:labneh", allergens: [.milk]))
        #expect(!prefs.allowsSuggesting(ref: "lib:liver-fried", allergens: []))
        #expect(prefs.allowsSuggesting(ref: "lib:chicken-breast-grilled", allergens: []))
    }

    @Test func favoritesAreFullyFamiliar() {
        let prefs = FoodPreferences(favorites: ["lib:tuna-water"])
        #expect(prefs.familiarity(ref: "lib:tuna-water", base: 0.2) == 1)
        #expect(prefs.familiarity(ref: "lib:dates", base: 0.2) == 0.2)
    }

    @Test func storageRoundTrips() {
        let set: Set<String> = ["b", "a", "c"]
        #expect(FoodPreferences.encodeSet(set) == "a,b,c")
        #expect(FoodPreferences.decodeSet("a, b,,c ") == set)
        #expect(FoodPreferences.decodeAllergens("milk,unknown,egg") == [.milk, .egg])
        #expect(FoodPreferences.encodeAllergens([.sesame, .egg]) == "egg,sesame")
    }

    @Test func quickPicksPutFavoritesThenFrequent() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let picks = QuickPicks.rank(
            counts: ["a": 5, "b": 9, "c": 5, "d": 1],
            lastUsed: ["a": now, "c": now.addingTimeInterval(-3600)],
            favorites: ["d", "z"], limit: 5)
        #expect(picks == ["d", "z", "b", "a", "c"])
    }
}

@Suite("Burn sources")
struct BurnSourceTests {
    @Test func activeEnergyWinsOverSteps() {
        // BMR 1830 × 1.1 + 650 active
        #expect(abs(EnergyBalance.burn(bmr: 1830, tdee: 2500, weightKg: 85, steps: 9000, activeEnergy: 650) - 2663) < 0.001)
        // No active energy → steps.
        #expect(abs(EnergyBalance.burn(bmr: 1830, tdee: 2500, weightKg: 85, steps: 9000, activeEnergy: 0) - 2502) < 0.001)
        #expect(EnergyBalance.burn(bmr: 1830, tdee: 2500, weightKg: 85, steps: nil, activeEnergy: nil) == 2500)
    }
}
