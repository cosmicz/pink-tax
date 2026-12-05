import PinkTaxCore
import XCTest
@testable import PinkTax

@MainActor
final class ConditionalPresentationTests: XCTestCase {
    func testUnequalPacksAreNeutralPerUnitAndNeverSave() async throws {
        let pair = try await comparison(status: .comparable)
        XCTAssertEqual(pair.presentation(at: pair.observedAt!), .conditionalUnitGap)
        XCTAssertNotNil(pair.unitGap)
        XCTAssertNil(pair.gap)
        let session = ShelfSession(clock: { pair.observedAt! })
        let slot = ShelfSlot(product: pair.product, comparison: pair, freshness: .fresh)
        XCTAssertTrue(session.outlineStyle(slot).dashed)
        XCTAssertLessThanOrEqual(session.outlineStyle(slot).width, 3)
        XCTAssertTrue(session.outlineLabel(slot).contains("per razor"))
        XCTAssertFalse(session.canSave(slot))
        XCTAssertFalse(TwinCard(session: session).verifiedPrices(pair))
    }

    func testConditionalFitHasUnitPricesWithoutGapOrPercent() async throws {
        let pair = try await comparison(status: .conditional)
        XCTAssertEqual(pair.presentation(at: pair.observedAt!), .conditionalUnitPrices)
        XCTAssertNotNil(pair.unitPrices)
        XCTAssertNil(pair.unitGap)
        XCTAssertNil(pair.gap)
        let session = ShelfSession(clock: { pair.observedAt! })
        let slot = ShelfSlot(product: pair.product, comparison: pair, freshness: .fresh)
        XCTAssertTrue(session.outlineStyle(slot).dashed)
        XCTAssertFalse(session.outlineLabel(slot).contains("%"))
        XCTAssertTrue(session.outlineLabel(slot).contains("per razor"))
        XCTAssertFalse(session.canSave(slot))
        XCTAssertFalse(TwinCard(session: session).verifiedPrices(pair))
    }

    private func comparison(status: SuitabilityStatus) async throws -> Comparison {
        let now = Date()
        let offers = SyntheticFixture.offers(observedAt: now)
        let b = offers[1]
        let alternative = Offer(title: "Synthetic men's sensitive razor 3 count", retailer: b.retailer,
            sku: b.sku, url: b.url, priceCents: b.priceCents, unitCount: 3, availability: b.availability,
            context: b.context, observedAt: now, evidence: b.evidence)
        let request = SuitabilityRequest(intendedUse: "Ordinary shaving", scanned: offers[0], alternative: alternative)
        let judgment = try await FakeSuitabilityJudge(status: status).judge(request)
        return DeterministicTwinMatcher().compare(product: SyntheticFixture.product, scanned: offers[0],
            alternative: alternative, suitability: judgment, now: now)
    }
}
