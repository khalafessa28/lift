import Foundation

/// A plate size and how many of them can go on each side of the bar.
struct PlateStock: Codable, Equatable, Sendable, Hashable {
    var kg: Double
    var perSide: Int
}

/// How to load a bar (SPEC §7).
struct PlateLoad: Equatable, Sendable {
    /// Plates for one side, largest first.
    var perSide: [Double]
    /// Bar plus both sides, kg.
    var total: Double
    /// `total` equals the target.
    var isExact: Bool
}

extension PlateStock {
    /// "25x4,20x4,…" ↔ plates; empty or unreadable text means the standard set.
    static func decode(_ raw: String) -> [PlateStock] {
        let list = raw.split(separator: ",").compactMap { part -> PlateStock? in
            let bits = part.split(separator: "x")
            guard bits.count == 2, let kg = Double(bits[0]), let n = Int(bits[1]), kg > 0, n >= 0 else { return nil }
            return PlateStock(kg: kg, perSide: n)
        }
        return list.isEmpty ? PlateCalculator.standardPlates : list.sorted { $0.kg > $1.kg }
    }

    static func encode(_ plates: [PlateStock]) -> String {
        plates.sorted { $0.kg > $1.kg }.map { "\($0.kg.formatted(.number.locale(Locale(identifier: "en_US_POSIX")).grouping(.never)))x\($0.perSide)" }
            .joined(separator: ",")
    }
}

enum PlateCalculator {
    /// Standard gym plates, kg, with four of each per side.
    static let standardPlates: [PlateStock] = [25, 20, 15, 10, 5, 2.5, 1.25].map { PlateStock(kg: $0, perSide: 4) }
    /// Common bars, kg: Olympic barbell, women's/technique bar, EZ bar.
    static let standardBars: [Double] = [20, 15, 10]

    /// The loadable weight nearest the target (the lighter one on a tie) and the plates per side, largest
    /// first and as few as possible. Below the bar alone, the bar alone. Works in 0.05 kg steps.
    static func load(target: Double, bar: Double, plates: [PlateStock]) -> PlateLoad {
        let unit = 0.05
        func units(_ kg: Double) -> Int { Int((kg / unit).rounded()) }
        let stock = plates.filter { $0.kg > 0 && $0.perSide > 0 }.sorted { $0.kg > $1.kg }
        let wantSide = max(0, units(target - bar) / 2)
        let maxSide = stock.reduce(0) { $0 + units($1.kg) * $1.perSide }
        let limit = min(maxSide, wantSide * 2 + units(stock.first?.kg ?? 0))

        // Fewest plates for each reachable per-side load (bounded knapsack, each plate one item).
        var best = [[Double]?](repeating: nil, count: limit + 1)
        best[0] = []
        for plate in stock {
            let size = units(plate.kg)
            for _ in 0..<plate.perSide {
                guard size <= limit else { break }
                for load in stride(from: limit, through: size, by: -1) {
                    guard let base = best[load - size] else { continue }
                    let candidate = (base + [plate.kg]).sorted(by: >)
                    if best[load].map({ better(candidate, than: $0) }) ?? true { best[load] = candidate }
                }
            }
        }
        var chosen = 0
        var distance = Int.max
        for (load, plates) in best.enumerated() where plates != nil {
            let d = abs(load - wantSide)
            if d < distance { (chosen, distance) = (load, d) }
        }
        let side = (best[chosen] ?? []).sorted(by: >)
        let total = bar + 2 * side.reduce(0, +)
        let rounded = (total * 100).rounded() / 100
        return PlateLoad(perSide: side, total: rounded, isExact: abs(rounded - target) < 0.001)
    }

    /// Fewer plates wins; on a tie, the bigger plates first (how a bar is usually loaded).
    private static func better(_ a: [Double], than b: [Double]) -> Bool {
        if a.count != b.count { return a.count < b.count }
        for (x, y) in zip(a, b) where x != y { return x > y }
        return false
    }
}
