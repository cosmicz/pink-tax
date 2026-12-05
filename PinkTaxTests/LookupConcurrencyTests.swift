import PinkTaxCore
import XCTest
@testable import PinkTax

@MainActor
final class LookupConcurrencyTests: XCTestCase {
    func testTwoProductsStartBeforeEitherLookupCompletes() async {
        let products = Array(FixtureCatalog.products.prefix(2))
        let finder = ControlledFinder()
        let session = ShelfSession(identifier: FakeProductIdentifier(products: products), finder: finder)
        session.scanSample()
        await settle { finder.requested.count == 2 }
        XCTAssertEqual(Set(finder.requested), Set(products.map(\.id)))
        session.reset(); finder.finishAll()
    }

    func testOnlyFiveProductsStartUntilOneCompletes() async {
        let products = (0..<6).map { copy(SyntheticFixture.product, id: "worker-\($0)") }
        let finder = ControlledFinder()
        let session = ShelfSession(identifier: FakeProductIdentifier(products: products), finder: finder)
        session.scanSample()
        await settle { finder.requested.count == 5 }
        XCTAssertEqual(Set(finder.requested), Set(products.prefix(5).map(\.id)))
        finder.finish(products[0].id)
        await settle { finder.requested.count == 6 }
        XCTAssertEqual(finder.requested.last, products[5].id)
        session.reset(); finder.finishAll()
    }

    func testIdenticalJudgmentsAreCoalescedAcrossConcurrentProducts() async {
        let products = [copy(SyntheticFixture.product, id: "left"), copy(SyntheticFixture.product, id: "right")]
        let offers = SyntheticFixture.offers(observedAt: Date())
        let judge = HeldJudge()
        let session = ShelfSession(identifier: FakeProductIdentifier(products: products),
            finder: FakeOfferFinder(offersByProductID: ["left": offers, "right": offers]), judge: judge)
        session.scanSample()
        await settle { session.slots.count == 2 && session.slots.allSatisfy { $0.phase == .completed } }
        for _ in 0..<1000 { if await judge.calls > 0 { break }; await Task.yield() }
        await judge.release()
        await settle { !session.isResolving }
        let calls = await judge.calls
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(session.slots.compactMap { $0.comparison?.suitability }.count, 2)
        session.reset(); await judge.release()
    }

    private func copy(_ product: ProductIdentity, id: String) -> ProductIdentity {
        ProductIdentity(id: id, brand: product.brand, name: product.name, variant: product.variant,
            unitCount: product.unitCount, unitName: product.unitName, marketedTo: product.marketedTo,
            audienceEvidence: product.audienceEvidence, specs: product.specs, box: product.box, confidence: product.confidence)
    }

    private func settle(_ condition: () -> Bool) async {
        for _ in 0..<1000 { if condition() { return }; await Task.yield() }
        XCTFail("Concurrent lookups did not settle")
    }
}
