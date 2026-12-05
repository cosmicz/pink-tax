import PinkTaxCore
import XCTest
@testable import PinkTax

@MainActor
final class ResolvedProductTests: XCTestCase {
    func testListingResolvedFormReachesSlotMatcherAndProvenance() async {
        let p = SyntheticFixture.product
        let original = ProductIdentity(id: p.id, brand: p.brand, name: p.name, variant: p.variant,
            unitCount: p.unitCount, unitName: p.unitName, marketedTo: p.marketedTo,
            audienceEvidence: p.audienceEvidence, specs: nil, box: p.box, confidence: p.confidence)
        let offers = SyntheticFixture.offers(observedAt: Date())
        let evidence = Evidence(quote: "Disposable sensitive razors", source: offers[0].url.absoluteString)
        let resolved = ProductIdentity(id: p.id, brand: p.brand, name: p.name, variant: p.variant,
            unitCount: p.unitCount, unitName: p.unitName, marketedTo: p.marketedTo,
            audienceEvidence: p.audienceEvidence, specs: offers[0].evidence.specs,
            box: p.box, confidence: p.confidence, formEvidence: evidence)
        let session = ShelfSession(identifier: FakeProductIdentifier(products: [original]),
            finder: ResolvedFinder(update: OfferLookupUpdate(phase: .completed, offers: offers, freshness: .fresh, resolvedProduct: resolved)))
        session.scanSample()
        for _ in 0..<1000 {
            if !session.identifying && !session.isResolving { break }
            await Task.yield()
        }
        XCTAssertEqual(session.slots.first?.product.formEvidence, evidence)
        XCTAssertEqual(session.slots.first?.product.box, original.box)
        XCTAssertEqual(session.slots.first?.comparison?.product.specs, resolved.specs)
        XCTAssertEqual(session.slots.first?.comparison?.presentation(at: session.now), .verifiedPremium)
        session.reset()
    }
}

private struct ResolvedFinder: OfferFinder {
    let update: OfferLookupUpdate
    func offers(for product: ProductIdentity) -> AsyncThrowingStream<OfferLookupUpdate, Error> {
        AsyncThrowingStream { $0.yield(update); $0.finish() }
    }
}
