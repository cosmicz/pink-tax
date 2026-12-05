import Foundation

/// Exact source values. Floating-point conversion is for display only.
public struct UnitPrice: Codable, Equatable, Sendable {
    public let priceCents: Int
    public let amount: Quantity
    public var quantity: Int? { amount.count }
    public var centsPerUnit: Double { Double(priceCents) / NSDecimalNumber(decimal: amount.amount).doubleValue }
    public init?(priceCents: Int, quantity: Int) {
        guard let amount = Quantity(amount: String(quantity), kind: .count) else { return nil }
        self.init(priceCents: priceCents, amount: amount)
    }
    public init?(priceCents: Int, amount: Quantity) {
        guard priceCents > 0 else { return nil }
        self.priceCents = priceCents; self.amount = amount
    }
    func costsLess(than other: UnitPrice) -> Bool {
        if let first = quantity, let second = other.quantity {
            let left = priceCents.multipliedFullWidth(by: second)
            let right = other.priceCents.multipliedFullWidth(by: first)
            return left.high == right.high ? left.low < right.low : left.high < right.high
        }
        guard let left = decimalProduct(Decimal(priceCents), other.amount.amount),
              let right = decimalProduct(Decimal(other.priceCents), amount.amount) else { return false }
        return left < right
    }
}

public struct UnitPricePair: Codable, Equatable, Sendable {
    public let scanned: UnitPrice
    public let alternative: UnitPrice
    public let unitName: String
    public init?(scanned: UnitPrice, alternative: UnitPrice, unitName: String) {
        guard scanned.amount.kind == alternative.amount.kind else { return nil }
        self.scanned = scanned; self.alternative = alternative; self.unitName = unitName
    }
}

public struct UnitPriceGap: Codable, Equatable, Sendable {
    public let scanned: UnitPrice
    public let alternative: UnitPrice
    public let percent: Double
    public var differenceCentsPerUnit: Double { scanned.centsPerUnit - alternative.centsPerUnit }
    public let unitName: String
    init(scanned: UnitPrice, alternative: UnitPrice, percent: Double, unitName: String = "razor") {
        self.scanned = scanned; self.alternative = alternative; self.percent = percent; self.unitName = unitName
    }
}

extension UnitPriceMath {
    public static func unitGap(scannedPriceCents: Int, scannedCount: Int, alternativePriceCents: Int, alternativeCount: Int) -> UnitPriceGap? {
        guard let a = UnitPrice(priceCents: scannedPriceCents, quantity: scannedCount),
              let b = UnitPrice(priceCents: alternativePriceCents, quantity: alternativeCount),
              let math = gap(scannedPriceCents: scannedPriceCents, scannedCount: scannedCount,
                alternativePriceCents: alternativePriceCents, alternativeCount: alternativeCount, unitName: "razor") else { return nil }
        return UnitPriceGap(scanned: a, alternative: b, percent: math.percent)
    }
}

extension UnitPrice {
    private enum CodingKeys: String, CodingKey { case priceCents, amount }
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let price = try values.decode(Int.self, forKey: .priceCents)
        let amount = try values.decode(Quantity.self, forKey: .amount)
        guard let valid = Self(priceCents: price, amount: amount) else {
            throw DecodingError.dataCorruptedError(forKey: .priceCents, in: values, debugDescription: "Positive price required")
        }
        self = valid
    }
}

extension UnitPriceMath {
    public static func relativePercent(scannedPriceCents: Int, scannedQuantity: Quantity,
                                      alternativePriceCents: Int, alternativeQuantity: Quantity) -> Double? {
        guard scannedPriceCents > 0, alternativePriceCents > 0, scannedQuantity.kind == alternativeQuantity.kind,
              let first = decimalProduct(Decimal(scannedPriceCents), alternativeQuantity.amount),
              let second = decimalProduct(Decimal(alternativePriceCents), scannedQuantity.amount),
              let difference = decimalDifference(first, second) else { return nil }
        return 100 * NSDecimalNumber(decimal: difference).doubleValue / NSDecimalNumber(decimal: second).doubleValue
    }
    public static func unitGap(scannedPriceCents: Int, scannedQuantity: Quantity,
                               alternativePriceCents: Int, alternativeQuantity: Quantity, unitName: String) -> UnitPriceGap? {
        guard let first = UnitPrice(priceCents: scannedPriceCents, amount: scannedQuantity),
              let second = UnitPrice(priceCents: alternativePriceCents, amount: alternativeQuantity),
              let percent = relativePercent(scannedPriceCents: scannedPriceCents, scannedQuantity: scannedQuantity,
                  alternativePriceCents: alternativePriceCents, alternativeQuantity: alternativeQuantity) else { return nil }
        return UnitPriceGap(scanned: first, alternative: second, percent: percent, unitName: unitName)
    }
}
