import Foundation

/// Entirely invented, explicitly labeled data for rehearsing premium styling and saving without network calls.
public enum SyntheticFixture {
    public static let product = ProductIdentity(id: "synthetic-premium", brand: "Rehearsal Brand",
        name: "Synthetic rehearsal razor", variant: "Sensitive", unitCount: 7, unitName: "razor", marketedTo: .women,
        audienceEvidence: Evidence(quote: "women's", source: "synthetic rehearsal label"),
        box: NormalizedBox(x: 0.2, y: 0.15, width: 0.6, height: 0.7), confidence: 1)

    public static func offers(observedAt: Date) -> [Offer] {
        [offer(audience: .women, price: 1699, observedAt: observedAt), offer(audience: .men, price: 1149, observedAt: observedAt)]
    }

    private static func offer(audience: Audience, price: Int, observedAt: Date) -> Offer {
        let url = URL(string: "https://example.com/rehearsal/\(audience.rawValue)")!
        let quote = audience == .women ? "women's" : "men's"
        return Offer(title: "Synthetic rehearsal \(quote) sensitive razor", retailer: "Synthetic rehearsal shop", sku: audience.rawValue,
            url: url, priceCents: price, unitCount: 7, availability: .inStock,
            context: OfferContext(seller: "Synthetic rehearsal shop", fulfilment: "online shipping", terms: "single synthetic pack", market: "synthetic rehearsal market"),
            observedAt: observedAt, evidence: OfferEvidence(brand: product.brand, selectedVariant: "Sensitive", variantVerified: true,
                unitName: "razor", quantityVerified: true,
                specs: ProductSpecs(category: "razor", format: "disposable", attributes: ["intendedUse": "body shaving"]),
                marketedTo: audience, audienceEvidence: Evidence(quote: quote, source: url.absoluteString), source: url.absoluteString))
    }
}
