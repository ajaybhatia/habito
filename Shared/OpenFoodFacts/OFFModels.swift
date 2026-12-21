import Foundation

nonisolated struct OFFProduct: Codable, Sendable, Equatable, Identifiable {
    static let defaultAttribution = "Open Food Facts (ODbL)"

    var id: String { barcode }

    let barcode: String
    let name: String
    let brand: String?
    let kcalPer100g: Double
    let proteinPer100g: Double
    let carbsPer100g: Double
    let fatPer100g: Double
    let fiberPer100g: Double?
    let servingSize: String?
    let quantity: String?
    let attribution: String

    init(
        barcode: String,
        name: String,
        brand: String? = nil,
        kcalPer100g: Double,
        proteinPer100g: Double,
        carbsPer100g: Double,
        fatPer100g: Double,
        fiberPer100g: Double? = nil,
        servingSize: String? = nil,
        quantity: String? = nil,
        attribution: String = OFFProduct.defaultAttribution
    ) {
        self.barcode = barcode
        self.name = name
        self.brand = brand
        self.kcalPer100g = kcalPer100g
        self.proteinPer100g = proteinPer100g
        self.carbsPer100g = carbsPer100g
        self.fatPer100g = fatPer100g
        self.fiberPer100g = fiberPer100g
        self.servingSize = servingSize
        self.quantity = quantity
        self.attribution = attribution
    }
}

nonisolated enum OFFError: Error, LocalizedError, Sendable, Equatable {
    case invalidBarcode
    case notFound
    case missingEnergy
    case networkUnavailable
    case serverError(Int)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .invalidBarcode:
            "Enter a valid barcode containing 8 to 14 digits."
        case .notFound:
            "No matching product was found. Try searching by name or adding a custom food."
        case .missingEnergy:
            "This product is missing calorie data. Add it as a custom food instead."
        case .networkUnavailable:
            "Open Food Facts is unavailable offline. Check your connection or use local foods."
        case .serverError(let code):
            "Open Food Facts returned an error (\(code)). Please try again later."
        case .invalidResponse:
            "Received an unreadable response from Open Food Facts. Please try again later."
        }
    }
}
