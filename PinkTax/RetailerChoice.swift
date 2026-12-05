import Foundation
import PinkTaxCore
import SwiftUI

enum Shop: String, CaseIterable, Identifiable, Sendable {
    case walgreens = "Walgreens", target = "Target"
    var id: String { rawValue }
}

@MainActor
final class RetailerChoice: ObservableObject {
    static let shared = RetailerChoice()
    @Published var selected: Shop {
        didSet { UserDefaults.standard.set(selected.rawValue, forKey: "retailer"); snapshot.set(selected) }
    }
    let snapshot: RetailerSnapshot
    init(defaults: UserDefaults = .standard) {
        // The take has one tested retailer. A previous Target selection must not route it elsewhere.
        defaults.set(Shop.walgreens.rawValue, forKey: "retailer")
        selected = .walgreens; snapshot = RetailerSnapshot(.walgreens)
    }
}

final class RetailerSnapshot: @unchecked Sendable {
    private let lock = NSLock()
    private var shop: Shop
    init(_ shop: Shop) { self.shop = shop }
    func set(_ shop: Shop) { lock.withLock { self.shop = shop } }
    var selected: Shop { lock.withLock { shop } }
}

struct RetailerRoutingFinder: OfferFinder {
    let choice: RetailerSnapshot
    let walgreens: any OfferFinder
    let target: any OfferFinder
    func offers(for product: ProductIdentity) -> AsyncThrowingStream<OfferLookupUpdate, Error> {
        (choice.selected == .walgreens ? walgreens : target).offers(for: product)
    }
}
