import Foundation
import Testing
@testable import PinkTaxCore

func shippedOffer(audience: Audience = .women, price: Int = 1699, online: String? = "fixture online",
                  shipping: String? = "Shipping\n\nArrives in 2-4 days", market: String? = "US online order",
                  evidenceSource: String? = nil, seller: String = "Walgreens", basis: SellerBasis = .inferred, sale: Bool = false) -> Offer {
    let url = URL(string: "https://www.walgreens.com/store/c/fixture/ID=\(audience.rawValue)-product")!
    let source = evidenceSource ?? url.absoluteString
    let title = audience == .women ? "FixtureCo Women's Sensitive Razor 7ct" : "FixtureCo Men's Sensitive Razor 7ct"
    return Offer(title: title, retailer: "Walgreens", sku: audience.rawValue, url: url, priceCents: price, unitCount: 7,
        availability: .inStock, context: OfferContext(seller: seller, fulfilment: "shipping", terms: "single-pack price", sellerBasis: basis,
            sellerEvidence: shipping.map { Evidence(quote: $0, source: source) }, market: market), observedAt: checked,
        evidence: OfferEvidence(brand: "FixtureCo", selectedVariant: "Sensitive", variantVerified: true, unitName: "razor", quantityVerified: true,
            specs: commonSpecs, marketedTo: audience, audienceEvidence: Evidence(quote: title, source: url.absoluteString), source: url.absoluteString),
        isSale: sale, priceEvidence: online.map { Evidence(quote: $0 == "fixture online" ? String(format: "$%.2f\nWhen ordered online", Double(price) / 100) : $0, source: source) })
}

@Test func positiveOwnOnlinePriceAndArrivalPermitInferredWalgreensShipping() {
    let result = ReviewedMatcher().compare(product: sampleProduct(), scanned: shippedOffer(), alternative: shippedOffer(audience: .men, price: 1149), now: checked)
    #expect(result.verdict == .premium)
    #expect(result.presentation(at: checked) == .verifiedPremium)
    #expect(result.gap?.packDifferenceCents == 550)
    #expect(result.scanned?.context.store == nil)
}

@Test(arguments: ["Shipping Out of stock", "Shipping Not available", "Shipping\nNot available\nArrives in 2-4 days", "Shipping\nArrives in 0-4 days", "Shipping\nArrives in 4-2 days"])
func unavailableOrInvalidShippingNeverUsesPickupAvailability(quote: String) {
    let result = ReviewedMatcher().compare(product: sampleProduct(), scanned: shippedOffer(shipping: quote), alternative: shippedOffer(audience: .men, price: 1149), now: checked)
    guard case .cannotCompare = result.verdict else { Issue.record("Unavailable shipping became a verified offer"); return }
    #expect(!result.canSave(at: checked))
}

@Test func shippingRequiresBothBoundQuotesAndAKnownMarket() {
    let invalid = [shippedOffer(online: nil), shippedOffer(online: "$16.99 shelf tag"), shippedOffer(shipping: nil),
        shippedOffer(market: nil), shippedOffer(evidenceSource: "https://www.walgreens.com/another-product")]
    for offer in invalid {
        let result = ReviewedMatcher().compare(product: sampleProduct(), scanned: offer, alternative: shippedOffer(audience: .men, price: 1149), now: checked)
        guard case .cannotCompare = result.verdict else { Issue.record("Missing/mismatched shipping evidence passed"); continue }
        #expect(!result.canSave(at: checked))
    }
}

@Test func shippingPreservesSellerMarketAndSaleConflicts() {
    let a = shippedOffer()
    let seller = ReviewedMatcher().compare(product: sampleProduct(), scanned: a,
        alternative: shippedOffer(audience: .men, price: 1149, seller: "Third party", basis: .explicit), now: checked)
    guard case .cannotCompare = seller.verdict else { Issue.record("Explicit seller was overridden"); return }
    let market = ReviewedMatcher().compare(product: sampleProduct(), scanned: a,
        alternative: shippedOffer(audience: .men, price: 1149, market: "US online order, Ship to 94103"), now: checked)
    #expect(market.presentation(at: checked) == .conditionalGap)
    #expect(!market.canSave(at: checked))
    let sale = ReviewedMatcher().compare(product: sampleProduct(), scanned: a,
        alternative: shippedOffer(audience: .men, price: 1149, sale: true), now: checked)
    guard case .cannotCompare(let reason) = sale.verdict else { Issue.record("Sale was compared with regular price"); return }
    #expect(reason.localizedCaseInsensitiveContains("sale"))
}
