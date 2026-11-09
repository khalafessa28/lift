import Foundation

/// A packaged product found by its barcode.
struct BarcodeProduct: Sendable, Equatable {
    var code: String
    var nameEn: String
    var nameAr: String
    var brand: String
    var per100g: Macros
    var servingGrams: Double?
}

/// Barcode lookups in the Open Food Facts database (free, no key) — SPEC §18.4.
struct OpenFoodFacts: Sendable {
    var session: URLSession = .shared

    enum LookupError: Error, Equatable { case notFound, noNutrition, offline, server }

    func product(barcode: String) async throws -> BarcodeProduct {
        let digits = barcode.filter(\.isNumber)
        var components = URLComponents(string: "https://world.openfoodfacts.org/api/v2/product/\(digits).json")!
        components.queryItems = [URLQueryItem(name: "fields", value: "code,product_name,product_name_en,product_name_ar,brands,nutriments,serving_quantity")]
        var request = URLRequest(url: components.url!, timeoutInterval: 20)
        request.setValue("Lift/1.0 (personal iOS app)", forHTTPHeaderField: "User-Agent")
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw LookupError.offline
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 404 { throw LookupError.notFound }
        guard status == 200 else { throw LookupError.server }
        return try Self.parse(data, code: digits)
    }

    static func parse(_ data: Data, code: String) throws -> BarcodeProduct {
        guard let json = try? JSONDecoder().decode(JSONValue.self, from: data) else { throw LookupError.server }
        guard json["status"]?.number == 1, let product = json["product"] else { throw LookupError.notFound }
        let n = product["nutriments"]
        let kcal = n?["energy-kcal_100g"]?.number ?? n?["energy_100g"]?.number.map { $0 / 4.184 }
        guard let kcal else { throw LookupError.noNutrition }
        let per100g = Macros(kcal: kcal.rounded(), protein: n?["proteins_100g"]?.number ?? 0,
                             carbs: n?["carbohydrates_100g"]?.number ?? 0, fat: n?["fat_100g"]?.number ?? 0)
        let generic = product["product_name"]?.string ?? ""
        let en = product["product_name_en"]?.string.flatMap { $0.isEmpty ? nil : $0 } ?? generic
        let ar = product["product_name_ar"]?.string.flatMap { $0.isEmpty ? nil : $0 } ?? (en.isEmpty ? generic : en)
        let brand = (product["brands"]?.string ?? "").split(separator: ",").first.map {
            $0.trimmingCharacters(in: .whitespaces)
        } ?? ""
        let serving = product["serving_quantity"]?.number.flatMap { $0 > 0 ? $0 : nil }
        return BarcodeProduct(code: code, nameEn: en.isEmpty ? code : en, nameAr: ar.isEmpty ? code : ar,
                              brand: brand, per100g: per100g, servingGrams: serving)
    }
}
