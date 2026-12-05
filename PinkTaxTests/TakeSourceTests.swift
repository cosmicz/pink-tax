import PinkTaxCore
import XCTest
@testable import PinkTax

@MainActor
final class TakeSourceTests: XCTestCase {
    func testShippingLabelNamesActualRetailerAndFulfilment() {
        XCTAssertEqual(priceSourceLabel(retailer: "Walgreens", fulfilment: "shipping", store: nil), "Walgreens.com online price, shipping")
        XCTAssertEqual(priceSourceLabel(retailer: "Target", fulfilment: "shipping", store: nil), "Target.com online price, shipping")
        XCTAssertEqual(priceSourceLabel(retailer: "Walgreens", fulfilment: "pickup", store: "Mission St"), "pickup at Mission St")
    }

    func testTakeRouteIgnoresPersistedTargetChoice() {
        let defaults = UserDefaults(suiteName: "TakeSourceTests")!
        defer { defaults.removePersistentDomain(forName: "TakeSourceTests") }
        defaults.set("Target", forKey: "retailer")
        XCTAssertEqual(RetailerChoice(defaults: defaults).snapshot.selected, .walgreens)
    }
}
