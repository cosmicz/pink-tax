import Foundation

public enum PriceDirection: String, Codable, Sendable { case scannedMore, alternativeMore, equal, unknown }

extension Comparison {
    public var direction: PriceDirection {
        guard let percent = gap?.percent ?? unitGap?.percent else { return .unknown }
        return percent > 0 ? .scannedMore : (percent < 0 ? .alternativeMore : .equal)
    }
    public var higherPricedOffer: Offer? {
        direction == .scannedMore ? scanned : (direction == .alternativeMore ? alternative : nil)
    }
    public var lowerPricedOffer: Offer? {
        direction == .scannedMore ? alternative : (direction == .alternativeMore ? scanned : nil)
    }
    /// The named denominator is lowerPricedOffer. The original gap.percent remains scanned relative to alternative.
    public var higherPricedPercent: Double? {
        guard let higher = higherPricedOffer, let lower = lowerPricedOffer,
              let first = higher.quantity, let second = lower.quantity,
              let price = higher.priceCents, let other = lower.priceCents else { return nil }
        return UnitPriceMath.relativePercent(scannedPriceCents: price, scannedQuantity: first,
            alternativePriceCents: other, alternativeQuantity: second)
    }
}
