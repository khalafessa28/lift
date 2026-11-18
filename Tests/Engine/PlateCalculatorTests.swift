import Foundation
import Testing
@testable import Lift

@Suite("Plate calculator — SPEC §7")
struct PlateCalculatorTests {
    let plates = PlateCalculator.standardPlates

    @Test func exactLoadsLargestFirst() {
        let load = PlateCalculator.load(target: 100, bar: 20, plates: plates)
        #expect(load == PlateLoad(perSide: [25, 15], total: 100, isExact: true))
        #expect(PlateCalculator.load(target: 62.5, bar: 20, plates: plates).perSide == [20, 1.25])
        #expect(PlateCalculator.load(target: 20, bar: 20, plates: plates).perSide == [])
    }

    @Test func nearestLoadableWhenNotExact() {
        // 61 kg: 60 (20 + 2×20) and 62.5 are both loadable; 60 is nearer.
        let load = PlateCalculator.load(target: 61, bar: 20, plates: plates)
        #expect(load.total == 60)
        #expect(!load.isExact)
        // Below the bar: the bar alone.
        #expect(PlateCalculator.load(target: 10, bar: 20, plates: plates).total == 20)
    }

    @Test func respectsTheStockAndUsesFewestPlates() {
        // Only two 20s and lots of 10s per side: 140 = 20 + 2 × (20 + 20 + 10 + 10).
        let stock = [PlateStock(kg: 20, perSide: 2), PlateStock(kg: 10, perSide: 6)]
        let load = PlateCalculator.load(target: 140, bar: 20, plates: stock)
        #expect(load.perSide == [20, 20, 10, 10])
        #expect(load.isExact)
        // More than the stock holds: the heaviest loadable.
        let max = PlateCalculator.load(target: 500, bar: 20, plates: stock)
        #expect(max.total == 20 + 2 * (40 + 60))
    }

    @Test func stockRoundTripsAsText() {
        let stock = [PlateStock(kg: 1.25, perSide: 2), PlateStock(kg: 20, perSide: 3)]
        #expect(PlateStock.encode(stock) == "20x3,1.25x2")
        #expect(PlateStock.decode("20x3,1.25x2") == stock.sorted { $0.kg > $1.kg })
        #expect(PlateStock.decode("") == PlateCalculator.standardPlates)
        #expect(PlateStock.decode("junk") == PlateCalculator.standardPlates)
    }

    @Test func greedyWouldFailButTheExactLoadIsFound() {
        // 15s and 10s only, 50 per side: greedy takes 15, 15, 15 and is stuck at 5 short; 15 + 15 + 10 + 10 works.
        let stock = [PlateStock(kg: 15, perSide: 4), PlateStock(kg: 10, perSide: 4)]
        let load = PlateCalculator.load(target: 120, bar: 20, plates: stock)
        #expect(load.isExact)
        #expect(load.perSide.reduce(0, +) == 50)
    }
}
