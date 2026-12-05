import Foundation

/// Recorded retailer evidence and the cross-provider-reviewed decision from December 4, 2026.
/// Rehearsal only: these capture times stay fixed and are not current store or venue prices.
public enum ReviewedKitFixture {
    public static let intendedUse = "New reusable starter kit for leg shaving, no existing handle or requirement for an included holder, precision trimmer or specialty skin feature."
    public static let replayTime = Date(timeIntervalSince1970: 1_796_436_000)
    private static let venusURL = URL(string: "https://www.target.com/p/-/A-80132059")!
    private static let fusionURL = URL(string: "https://www.target.com/p/-/A-13356801")!
    private static let venusTitle = "Venus Extra Smooth Sensitive 5-Blade Women's Razor with 2 Razor Blade Refills and Shower Holder 2ct"
    private static let fusionTitle = "Gillette Fusion5 Men's Razor with 2 Razor Blade Refills: Manual Power, 5 Blades, Face Application 2ct"

    public static let product = ProductIdentity(id: "reviewed-starter-kit", brand: "Venus", name: venusTitle,
        variant: venusTitle, unitCount: 1, unitName: "starter kit", marketedTo: .unknown,
        box: NormalizedBox(x: 0.2, y: 0.1, width: 0.55, height: 0.7))

    public static let selection = OfferSelection(scanned: offer(women: true), alternatives: [offer(women: false)])

    public static let judgment: SuitabilityJudgment = {
        let a = selection.scanned!, b = selection.alternatives[0]
        return SuitabilityJudgment(scannedKey: a.suitabilityKey, alternativeKey: b.suitabilityKey, status: .comparable,
            statedUse: intendedUse, sharedFeatures: ["One handle and two five-blade cartridges", "Suitable for the stated new leg-shaving kit need"],
            materialDifferences: ["Venus includes a shower holder and sensitive-skin positioning", "Fusion5 has a trimmer and a different refill family"],
            reason: "Recorded price-blind GPT-4.1 judgment, independently reviewed for starting with a new handle",
            evidence: [Evidence(quote: venusTitle, source: venusURL.absoluteString), Evidence(quote: fusionTitle, source: fusionURL.absoluteString)])
    }()

    private static func offer(women: Bool) -> Offer {
        let url = women ? venusURL : fusionURL
        let title = women ? venusTitle : fusionTitle
        let contentsQuote = women ? "this reusable handle works with any Venus blade refill" : "Featuring a durable razor handle"
        return Offer(title: title, retailer: "Target", sku: women ? "A-80132059" : "A-13356801", url: url,
            priceCents: women ? 1499 : 1399, unitCount: 1, availability: .limitedAvailability,
            context: OfferContext(seller: "Target", store: "Christiana", fulfilment: "pickup",
                terms: "One kit at displayed price before coupons or multi-buy rewards", sellerBasis: .inferred,
                sellerEvidence: Evidence(quote: "Pickup at Christiana", source: url.absoluteString)),
            observedAt: Date(timeIntervalSince1970: women ? 1_796_435_832 : 1_796_435_968),
            evidence: OfferEvidence(brand: women ? "Venus" : "Gillette Fusion5", selectedVariant: title, variantVerified: true,
                unitName: "starter kit", quantityVerified: true,
                specs: ProductSpecs(category: "razor", format: "starter kit", attributes: ["handles": "1", "cartridges": "2", "blades": "5", "contentsQuote": contentsQuote]),
                marketedTo: women ? .women : .men, audienceEvidence: Evidence(quote: title, source: url.absoluteString),
                source: url.absoluteString, details: "Recorded Target Christiana pickup; seller inferred from retailer-operated pickup. \(title) \(contentsQuote)"))
    }
}
