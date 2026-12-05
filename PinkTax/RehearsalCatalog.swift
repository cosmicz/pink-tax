import Foundation
import PinkTaxCore

/// Recorded retailer observations keep their original capture times.
enum RehearsalCatalog {
    static let intendedUse = ReviewedKitFixture.intendedUse
    static let headline: ProductIdentity = {
        let p = ReviewedKitFixture.product
        return ProductIdentity(id: p.id, brand: p.brand, name: p.name, variant: p.variant,
            unitCount: p.unitCount, unitName: p.unitName, marketedTo: p.marketedTo,
            audienceEvidence: p.audienceEvidence, specs: p.specs,
            box: NormalizedBox(x: 0.03, y: 0.2, width: 0.2, height: 0.6), confidence: 1)
    }()
    static var products: [ProductIdentity] { [headline] + FixtureCatalog.products.dropFirst() }
    static let offers = [ReviewedKitFixture.selection.scanned!] + ReviewedKitFixture.selection.alternatives
}

struct RehearsalOfferFinder: OfferFinder {
    let clock: @Sendable () -> Date
    func offers(for product: ProductIdentity) -> AsyncThrowingStream<OfferLookupUpdate, Error> {
        guard product.id == RehearsalCatalog.headline.id else { return FakeOfferFinder().offers(for: product) }
        return AsyncThrowingStream { continuation in
            continuation.yield(OfferLookupUpdate(phase: .completed,
                freshness: OfferFreshness.classify(offers: RehearsalCatalog.offers, now: clock()),
                selection: ReviewedKitFixture.selection))
            continuation.finish()
        }
    }
}
