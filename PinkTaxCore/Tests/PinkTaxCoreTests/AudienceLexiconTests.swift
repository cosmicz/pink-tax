import Foundation
import Testing
@testable import PinkTaxCore

func audienceTitleOffer(_ base: Offer, title: String, audience: Audience, quote: String? = nil) -> Offer {
    Offer(title: title, retailer: base.retailer, sku: base.sku, url: base.url, priceCents: base.priceCents, unitCount: base.unitCount,
        availability: base.availability, context: base.context, observedAt: base.observedAt,
        evidence: OfferEvidence(brand: base.evidence.brand, selectedVariant: base.evidence.selectedVariant, variantVerified: true,
            unitName: base.evidence.unitName, quantityVerified: true, specs: base.evidence.specs, marketedTo: audience,
            audienceEvidence: Evidence(quote: quote ?? title, source: base.evidence.source), source: base.evidence.source,
            details: title + " " + (quote ?? ""), quantity: base.evidence.quantity, brandFamily: base.evidence.brandFamily))
}

@Test(arguments: ["Womens", "Ladies", "Women's", "Lady"])
func genderedTitleCannotMasqueradeAsUnmarked(marker: String) {
    let a = sizedOffer(audience: .women)
    let b = audienceTitleOffer(sizedOffer(price: 649, audience: .unmarked), title: "Degree \(marker) Original", audience: .unmarked)
    let result = ReviewedMatcher().compare(product: sizedProduct(audience: .women), scanned: a, alternative: b, now: checked)
    guard case .cannotCompare = result.verdict else { Issue.record("Gendered title was accepted as unmarked"); return }
    #expect(!result.canSave(at: checked))
}

@Test(arguments: ["For Men & Women", "Men's Original"])
func dualOrOppositeTitleCannotBeAcceptedAsWomen(title: String) {
    let a = sizedOffer(audience: .men)
    let b = audienceTitleOffer(sizedOffer(price: 649, audience: .women), title: "Degree \(title)", audience: .women, quote: title == "Men's Original" ? "Women's formula" : nil)
    let result = ReviewedMatcher().compare(product: sizedProduct(), scanned: a, alternative: b, now: checked)
    guard case .cannotCompare = result.verdict else { Issue.record("Opposite or dual gender evidence reached a premium"); return }
    #expect(!result.canSave(at: checked))
}

@Test(arguments: [("Women's", AudienceTextKind.women), ("Womens", .women), ("Ladies", .women), ("Lady Speed Stick", .women),
                  ("Men+Care", .men), ("MENS", .men), ("For Men & Women", .both), ("Unisex", .unisex), ("Degree Original", .unspecified)])
func sharedAudienceLexiconUsesWholeWordsAndRefusesDualEvidence(value: (String, AudienceTextKind)) {
    #expect(AudienceLexicon.classify(value.0) == value.1)
}

@Test func explicitDualPhotoLabelCannotDisappearIntoListingFallback() {
    let product = ProductIdentity(brand: "Degree", name: "Degree", variant: "Regular", unitCount: nil, unitName: "oz",
        marketedTo: .women, audienceEvidence: Evidence(quote: "For Men & Women", source: "photo label"), quantity: Quantity(amount: "2.6", kind: .oz))
    let result = ReviewedMatcher().compare(product: product, scanned: sizedOffer(audience: .women),
        alternative: sizedOffer(price: 649, audience: .men), now: checked)
    guard case .cannotCompare = result.verdict else { Issue.record("Explicit dual label was treated as unreadable"); return }
    #expect(!result.canSave(at: checked))
}

@Test func neutralTitleCannotHideProductOwnedGenderEvidence() {
    let base = sizedOffer(price: 649, audience: .unmarked)
    let a = sizedOffer(audience: .women)
    let b = Offer(title: base.title, retailer: base.retailer, sku: base.sku, url: base.url, priceCents: base.priceCents,
        unitCount: nil, availability: base.availability, context: base.context, observedAt: base.observedAt,
        evidence: OfferEvidence(brand: base.evidence.brand, selectedVariant: "Regular", variantVerified: true,
            unitName: "oz", quantityVerified: true, specs: base.evidence.specs, marketedTo: .unmarked,
            audienceEvidence: base.evidence.audienceEvidence, source: base.evidence.source,
            details: "Product description: made for men", quantity: base.quantity, brandFamily: base.evidence.brandFamily))
    let result = ReviewedMatcher().compare(product: sizedProduct(audience: .women), scanned: a, alternative: b, now: checked)
    guard case .cannotCompare = result.verdict else { Issue.record("Neutral title hid product-owned audience wording"); return }
    #expect(!result.canSave(at: checked))
}
