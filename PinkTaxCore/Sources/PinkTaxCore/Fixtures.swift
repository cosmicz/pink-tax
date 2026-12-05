import Foundation

/// Sanitized examples from the event's live retailer checks. These are rehearsal data, not live prices.
public enum FixtureCatalog {
    public static let products: [ProductIdentity] = [
        product(id: "venus", brand: "Gillette", name: "Venus Sensitive", variant: "Sensitive 7ct", count: 7, blades: 3, x: 0.03),
        product(id: "dealworthy", brand: "Dealworthy", name: "Twin Blade Women's Razor", variant: "Twin Blade 12ct", count: 12, blades: 2, x: 0.27),
        product(id: "upup", brand: "up&up", name: "5-Blade Women's Razor", variant: "5-Blade 2ct", count: 2, blades: 5, x: 0.51),
        product(id: "unknown", brand: nil, name: "Unreadable label", variant: nil, count: nil, blades: 0, x: 0.75)
    ]

    public static func offers(for product: ProductIdentity, observedAt: Date) -> [Offer] {
        switch product.id {
        case "venus":
            return [offer(product: product, audience: .women, title: "Gillette Venus Sensitive Women's 7ct", sku: "400692124", price: 1699, retailer: "Walgreens", url: "https://www.walgreens.com/store/c/venus/ID=300470053-product", observedAt: observedAt),
                    offer(product: product, audience: .men, title: "Gillette Sensor3 Sensitive Men's 7ct", sku: "400632038", price: 1149, retailer: "Walgreens", url: "https://www.walgreens.com/store/c/sensor3/ID=300410859-product", observedAt: observedAt)]
        case "dealworthy":
            return [offer(product: product, audience: .women, title: "Dealworthy Twin Blade Women's Razor 12ct", sku: "A-1003954751", price: 229, observedAt: observedAt),
                    offer(product: product, audience: .men, title: "Dealworthy Twin Blade Men's Razor 12ct", sku: "A-94767331", price: 229, observedAt: observedAt)]
        case "upup":
            return [offer(product: product, audience: .women, title: "up&up 5-Blade Women's Razor 2ct", sku: "A-94767289", price: 369, observedAt: observedAt),
                    offer(product: product, audience: .men, title: "up&up 5-Blade Men's Razor 2ct", sku: "A-94767287", price: 389, observedAt: observedAt)]
        default: return []
        }
    }

    private static func product(id: String, brand: String?, name: String, variant: String?, count: Int?, blades: Int, x: Double) -> ProductIdentity {
        ProductIdentity(id: id, brand: brand, name: name, variant: variant, unitCount: count, unitName: "razor",
                        marketedTo: brand == nil ? .unknown : .women,
                        audienceEvidence: brand == nil ? nil : Evidence(quote: "women's", source: "fixture label"),
                        specs: ProductSpecs(category: "razor", format: "disposable", attributes: ["blades": String(blades), "intendedUse": "body", "head": id == "upup" ? "moisture halo" : "pivoting"]),
                        box: NormalizedBox(x: x, y: id == "unknown" ? 0.1 : 0.2, width: 0.2, height: id == "unknown" ? 0.25 : 0.6), confidence: brand == nil ? 0.2 : 0.95)
    }

    private static func offer(product: ProductIdentity, audience: Audience, title: String, sku: String, price: Int,
                              retailer: String = "Target", url: String? = nil, observedAt: Date) -> Offer {
        let source = url ?? "https://www.target.com/p/-/\(sku)"
        var attributes = product.specs?.attributes ?? [:]
        if product.id == "venus" { attributes["intendedUse"] = audience == .women ? "body" : "face" }
        if product.id == "dealworthy", audience == .men { attributes["intendedUse"] = "face, head, or neck" }
        if product.id == "upup", audience == .men { attributes["head"] = "trimmer" }
        let specs = ProductSpecs(category: "razor", format: "disposable", attributes: attributes)
        return Offer(title: title, retailer: retailer, sku: sku, url: URL(string: source)!, priceCents: price,
                     unitCount: product.unitCount, availability: .inStock,
                     context: OfferContext(seller: retailer, fulfilment: "online shipping", terms: "single pack before coupons"),
                     observedAt: observedAt,
                     evidence: OfferEvidence(brand: product.brand, selectedVariant: product.variant, variantVerified: true,
                                             unitName: "razor", quantityVerified: true, specs: specs,
                                             marketedTo: audience, audienceEvidence: Evidence(quote: audience == .women ? "women's" : "men's", source: source), source: source))
    }
}
