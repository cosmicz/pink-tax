import Foundation

public enum SuitabilityStatus: String, Codable, Sendable { case comparable, conditional, insufficient }

/// Deliberately excludes price, percentage and any proposed verdict.
public struct SuitabilityProduct: Codable, Equatable, Sendable {
    public let offerKey: String
    public let title: String
    public let evidence: OfferEvidence
    public init(offerKey: String, title: String, evidence: OfferEvidence) {
        self.offerKey = offerKey; self.title = title; self.evidence = evidence
    }
}

public struct SuitabilityRequest: Codable, Equatable, Sendable {
    public let intendedUse: String
    public let scanned: SuitabilityProduct
    public let alternative: SuitabilityProduct
    public init(intendedUse: String, scanned: Offer, alternative: Offer) {
        self.intendedUse = intendedUse
        self.scanned = SuitabilityProduct(offerKey: scanned.suitabilityKey, title: scanned.title, evidence: scanned.evidence)
        self.alternative = SuitabilityProduct(offerKey: alternative.suitabilityKey, title: alternative.title, evidence: alternative.evidence)
    }
}

public struct SuitabilityJudgment: Codable, Equatable, Sendable {
    public let scannedKey: String
    public let alternativeKey: String
    public let status: SuitabilityStatus
    public let statedUse: String
    public let sharedFeatures: [String]
    public let materialDifferences: [String]
    public let conditions: [String]
    public let reason: String
    public let evidence: [Evidence]
    public init(scannedKey: String, alternativeKey: String, status: SuitabilityStatus, statedUse: String,
                sharedFeatures: [String], materialDifferences: [String], conditions: [String] = [], reason: String, evidence: [Evidence]) {
        self.scannedKey = scannedKey; self.alternativeKey = alternativeKey; self.status = status; self.statedUse = statedUse
        self.sharedFeatures = sharedFeatures; self.materialDifferences = materialDifferences; self.conditions = conditions
        self.reason = reason; self.evidence = evidence
    }
}

extension Offer {
    /// A selected SKU is authoritative only with variant evidence; absent SKUs retain the full URL.
    public var identityKey: String {
        stableKey([retailer.lowercased(), sku ?? url.absoluteString, evidence.selectedVariant ?? "",
                   (quantity?.kind == .count ? String(quantity?.count ?? 0) : quantity.map { $0.kind.rawValue + ":" + $0.text }) ?? "0",
                   quantity?.kind == .count ? (evidence.unitName ?? "") : (quantity?.kind.rawValue ?? ""), currency, context.seller,
                   canonicalStore(context.store), context.fulfilment, context.terms, context.market ?? ""])
    }
    /// Bind a judgment to the actual evidence, so changed specs cannot reuse an old approval.
    public var suitabilityKey: String {
        let specs = evidence.specs
        let attributes = (specs?.attributes ?? [:]).sorted { $0.key < $1.key }.flatMap { [$0.key, $0.value] }
        return stableKey([identityKey, title, evidence.brand ?? "", specs?.category ?? "", specs?.format ?? "",
                          evidence.marketedTo.rawValue, evidence.audienceEvidence?.quote ?? "", evidence.source,
                          evidence.details] + attributes)
    }
}

func stableKey(_ components: [String]) -> String {
    components.map { "\($0.utf8.count):\($0)" }.joined()
}
