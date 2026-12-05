import Foundation

public struct FakeProductIdentifier: ProductIdentifier {
    public let products: [ProductIdentity]
    public init(products: [ProductIdentity] = FixtureCatalog.products) { self.products = products }
    public func identify(imageData: Data) async throws -> [ProductIdentity] { products }
}

public struct FakeOfferFinder: OfferFinder {
    public let observedAt: Date
    public let offersByProductID: [String: [Offer]]
    public init(observedAt: Date = Date(), offersByProductID: [String: [Offer]] = [:]) {
        self.observedAt = observedAt; self.offersByProductID = offersByProductID
    }
    public func offers(for product: ProductIdentity) -> AsyncThrowingStream<OfferLookupUpdate, Error> {
        AsyncThrowingStream { continuation in
            continuation.yield(OfferLookupUpdate(phase: .pending))
            continuation.yield(OfferLookupUpdate(phase: .completed, offers: offersByProductID[product.id] ?? FixtureCatalog.offers(for: product, observedAt: observedAt), freshness: .fresh))
            continuation.finish()
        }
    }
}

public struct FakeTwinMatcher: TwinMatcher {
    public let verdict: Verdict
    public init(verdict: Verdict = .cannotCompare(reason: "Fixture matcher; inject the deterministic matcher for verdicts")) {
        self.verdict = verdict
    }
    public func compare(product: ProductIdentity, scanned: Offer?, alternative: Offer?, suitability: SuitabilityJudgment?, now: Date) -> Comparison {
        Comparison(product: product, scanned: scanned, alternative: alternative, verdict: verdict, suitability: suitability)
    }
    public func match(product: ProductIdentity, offers: [Offer], suitability: [SuitabilityJudgment], now: Date) -> Comparison {
        DeterministicTwinMatcher().match(product: product, offers: offers, suitability: suitability, now: now)
    }
}

public struct FakeSuitabilityJudge: SuitabilityJudge {
    public let status: SuitabilityStatus
    public init(status: SuitabilityStatus = .insufficient) { self.status = status }
    public func judge(_ request: SuitabilityRequest) async throws -> SuitabilityJudgment {
        SuitabilityJudgment(scannedKey: request.scanned.offerKey, alternativeKey: request.alternative.offerKey,
            status: status, statedUse: request.intendedUse, sharedFeatures: ["Fixture-only shared use"],
            materialDifferences: [], reason: "Synthetic rehearsal judgment; not live evidence",
            evidence: [Evidence(quote: request.scanned.title, source: request.scanned.evidence.source),
                       Evidence(quote: request.alternative.title, source: request.alternative.evidence.source)])
    }
}

public actor FakeDodgeStore: DodgeStore {
    private var ledger: DodgeLedger
    public init() { ledger = DodgeLedger() }
    public func items() async throws -> [DodgedItem] { ledger.items }
    public func save(_ comparison: Comparison, at now: Date) async throws -> DodgeSaveResult {
        try ledger.save(comparison, at: now)
    }
}
