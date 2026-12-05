import Foundation

public enum QuantityKind: String, Codable, Sendable { case count, oz, flOz }

/// A positive exact decimal amount in a single dimension. Parsing never goes through Double.
public struct Quantity: Codable, Equatable, Sendable {
    public let amount: Decimal
    public let kind: QuantityKind
    public var text: String { NSDecimalNumber(decimal: amount).stringValue }
    public var count: Int? { kind == .count ? NSDecimalNumber(decimal: amount).intValue : nil }
    public init?(amount text: String, kind: QuantityKind) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.range(of: #"^(?:[0-9]+(?:\.[0-9]+)?|\.[0-9]+)$"#, options: .regularExpression) != nil else { return nil }
        let pieces = text.split(separator: ".", omittingEmptySubsequences: false)
        let integer = String(pieces[0].drop(while: { $0 == "0" }))
        let fraction = pieces.count == 2 ? String(pieces[1]).replacingOccurrences(of: #"0+$"#, with: "", options: .regularExpression) : ""
        let normalized = (integer.isEmpty ? "0" : integer) + (fraction.isEmpty ? "" : "." + fraction)
        if kind == .count {
            guard fraction.isEmpty, let count = Int(normalized), count > 0 else { return nil }
        } else {
            let significant = (integer + fraction).drop(while: { $0 == "0" }).count
            guard significant <= 18, fraction.count <= 9 else { return nil }
        }
        guard let amount = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")), amount > 0 else { return nil }
        self.amount = amount; self.kind = kind
    }
    private enum CodingKeys: String, CodingKey { case amount, kind }
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let text = try values.decode(String.self, forKey: .amount)
        let kind = try values.decode(QuantityKind.self, forKey: .kind)
        guard let quantity = Self(amount: text, kind: kind) else {
            throw DecodingError.dataCorruptedError(forKey: .amount, in: values, debugDescription: "Invalid exact positive quantity")
        }
        self = quantity
    }
    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(text, forKey: .amount); try values.encode(kind, forKey: .kind)
    }
}

func legacyQuantity(count: Int?, unitName: String?) -> Quantity? {
    let unit = canonicalStore(unitName)
    guard !unit.isEmpty, !["oz", "ounce", "ounces", "fl oz", "floz", "fluid ounce", "fluid ounces"].contains(unit), let count else { return nil }
    return Quantity(amount: String(count), kind: .count)
}

extension ProductIdentity {
    public var resolvedQuantity: Quantity? { quantity ?? legacyQuantity(count: unitCount, unitName: unitName) }
}
extension Offer {
    public var quantity: Quantity? { evidence.quantity ?? legacyQuantity(count: unitCount, unitName: evidence.unitName) }
}

func decimalProduct(_ a: Decimal, _ b: Decimal) -> Decimal? {
    var a = a, b = b, result = Decimal()
    guard NSDecimalMultiply(&result, &a, &b, .plain) == .noError else { return nil }
    return result
}
func decimalDifference(_ a: Decimal, _ b: Decimal) -> Decimal? {
    var a = a, b = b, result = Decimal()
    guard NSDecimalSubtract(&result, &a, &b, .plain) == .noError else { return nil }
    return result
}

extension Offer {
    public var unitPrice: UnitPrice? {
        guard let priceCents, let quantity else { return nil }
        return UnitPrice(priceCents: priceCents, amount: quantity)
    }
    public var unitPriceUnitName: String? {
        quantity.map { quantityUnitName($0, countName: evidence.unitName) }
    }
}
