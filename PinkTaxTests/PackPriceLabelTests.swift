import PinkTaxCore
import XCTest
@testable import PinkTax

@MainActor
final class PackPriceLabelTests: XCTestCase {
    func testSingleKitKeepsItsPurchaseUnit() {
        let gap = PriceGap(packDifferenceCents: 100, percent: 7.1, quantity: 1, unitName: "starter kit")
        XCTAssertEqual(gap.formattedPackDifference, money(100) + " per starter kit")
    }

    func testSevenRazorPackGapIsLabelledPerPack() async throws {
        let now = Date()
        let offers = SyntheticFixture.offers(observedAt: now)
        let request = SuitabilityRequest(intendedUse: "Body shaving", scanned: offers[0], alternative: offers[1])
        let judgment = try await FakeSuitabilityJudge(status: .comparable).judge(request)
        let product = SyntheticFixture.product
        let comparison = DeterministicTwinMatcher().compare(product: product, scanned: offers[0],
            alternative: offers[1], suitability: judgment, now: now)

        XCTAssertEqual(comparison.presentation(at: now), .verifiedPremium)
        let slot = ShelfSlot(product: product, comparison: comparison, freshness: .fresh)
        let label = ShelfSession(clock: { now }).outlineLabel(slot)
        XCTAssertTrue(label.contains(money(550) + " per 7-count pack"), label)
    }
}
