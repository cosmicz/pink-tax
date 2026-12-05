import Foundation

public protocol ProductIdentifier: Sendable {
    func identify(imageData: Data) async throws -> [ProductIdentity]
}

/// May emit a cached comparison followed by refresh completion. Consumers must process every update.
public protocol OfferFinder: Sendable {
    func offers(for product: ProductIdentity) -> AsyncThrowingStream<OfferLookupUpdate, Error>
}

public protocol SuitabilityJudge: Sendable {
    func judge(_ request: SuitabilityRequest) async throws -> SuitabilityJudgment
}

public protocol TwinMatcher: Sendable {
    func compare(product: ProductIdentity, scanned: Offer?, alternative: Offer?, suitability: SuitabilityJudgment?, now: Date) -> Comparison
    func match(product: ProductIdentity, offers: [Offer], suitability: [SuitabilityJudgment], now: Date) -> Comparison
}

extension TwinMatcher {
    public func match(product: ProductIdentity, lookup: OfferLookupUpdate, suitability: [SuitabilityJudgment] = [], now: Date) -> Comparison {
        if let selection = lookup.selection {
            return chooseComparison(product: product, selection: selection, suitability: suitability, now: now, matcher: self)
        }
        return match(product: product, offers: lookup.offers, suitability: suitability, now: now)
    }
    public func suitabilityRequests(product: ProductIdentity, lookup: OfferLookupUpdate, intendedUse: String) -> [SuitabilityRequest] {
        if let selection = lookup.selection {
            return DeterministicTwinMatcher().suitabilityRequests(product: product, selection: selection, intendedUse: intendedUse)
        }
        return suitabilityRequests(product: product, offers: lookup.offers, intendedUse: intendedUse)
    }
    public func suitabilityRequests(product: ProductIdentity, offers: [Offer], intendedUse: String) -> [SuitabilityRequest] {
        DeterministicTwinMatcher().suitabilityRequests(product: product, offers: offers, intendedUse: intendedUse)
    }
    public func compare(product: ProductIdentity, scanned: Offer?, alternative: Offer?, now: Date) -> Comparison {
        compare(product: product, scanned: scanned, alternative: alternative, suitability: nil, now: now)
    }
    public func match(product: ProductIdentity, offers: [Offer], now: Date) -> Comparison {
        match(product: product, offers: offers, suitability: [], now: now)
    }
}

public protocol DodgeStore: Sendable {
    func items() async throws -> [DodgedItem]
    func save(_ comparison: Comparison, at now: Date) async throws -> DodgeSaveResult
}
