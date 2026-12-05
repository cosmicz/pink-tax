import Foundation
import Testing
@testable import PinkTaxCore

func kitProduct() -> ProductIdentity {
    ProductIdentity(brand: "FixtureCo", name: "Synthetic starter kit", variant: "Sensitive", unitCount: 1,
        unitName: "starter kit", marketedTo: .unknown)
}

func kitOffer(handles: Int? = 1, cartridges: Int? = 2, blades: Int? = 5, quote: String? = "1 handle and 2 cartridges",
              audience: Audience = .women, price: Int = 1499) -> Offer {
    let base = sampleOffer(price: price, count: 1, audience: audience, audienceQuote: audience == .women ? "women's" : "men's", unit: "starter kit")
    var attributes: [String: String] = [:]
    if let handles { attributes["handles"] = String(handles) }
    if let cartridges { attributes["cartridges"] = String(cartridges) }
    if let blades { attributes["blades"] = String(blades) }
    let sourceContents = "\(handles ?? 1) handle and \(cartridges ?? 2) cartridges"
    if let quote { attributes["contentsQuote"] = quote == "1 handle and 2 cartridges" ? sourceContents : quote }
    return Offer(title: base.title, retailer: base.retailer, sku: base.sku, url: base.url, priceCents: price, unitCount: 1,
        availability: .inStock, context: base.context, observedAt: checked,
        evidence: OfferEvidence(brand: "FixtureCo", selectedVariant: "Sensitive", variantVerified: true, unitName: "starter kit",
            quantityVerified: true, specs: ProductSpecs(category: "razor", format: "starter kit", attributes: attributes), marketedTo: audience,
            audienceEvidence: base.evidence.audienceEvidence, source: base.evidence.source, details: "\(sourceContents); \(blades ?? 5) blades per cartridge"))
}

@Test func kitCountAloneCannotVerifyContents() {
    let invalid = [kitOffer(handles: nil), kitOffer(cartridges: nil), kitOffer(blades: nil), kitOffer(quote: nil),
                   kitOffer(handles: 0), kitOffer(cartridges: 0), kitOffer(blades: 0), kitOffer(quote: "Unattributed invented contents"), kitOffer(quote: "9 handles and 9 cartridges")]
    let alternative = kitOffer(audience: .men, price: 1399)
    for a in invalid {
        let result = ReviewedMatcher().compare(product: kitProduct(), scanned: a, alternative: alternative, now: checked)
        guard case .cannotCompare = result.verdict else { Issue.record("2ct or a single kit unit cannot prove contents"); continue }
        #expect(result.gap == nil)
        #expect(!result.canSave(at: checked))
    }
}

@Test(arguments: [(1, 1), (2, 2)])
func unequalKitQuantitiesAreInconclusiveBeforeTheModel(contents: (Int, Int)) {
    let a = kitOffer(), b = kitOffer(handles: contents.0, cartridges: contents.1, audience: .men, price: 1399)
    let result = DeterministicTwinMatcher().compare(product: kitProduct(), scanned: a, alternative: b, now: checked)
    guard case .inconclusive = result.verdict else { Issue.record("Kit quantities must be validated before suitability"); return }
    #expect(result.gap == nil)
    #expect(!result.canSave(at: checked))
    let lookup = OfferLookupUpdate(phase: .completed, selection: OfferSelection(scanned: a, alternatives: [b]))
    #expect(DeterministicTwinMatcher().suitabilityRequests(product: kitProduct(), lookup: lookup, intendedUse: "Ordinary listing-supported use").isEmpty)
}

@Test func equalKitQuantitiesLeaveBladeDesignToTheSuitabilityModel() {
    let a = kitOffer(), b = kitOffer(blades: 3, audience: .men, price: 1399)
    let result = ReviewedMatcher().compare(product: kitProduct(), scanned: a, alternative: b, now: checked)
    #expect(result.verdict == .premium)
    #expect(result.gap?.packDifferenceCents == 100)
    #expect(result.gap?.quantity == 1)
    #expect(result.presentation(at: checked) == .verifiedPremium)
    #expect(result.alternative?.evidence.specs?.attributes["blades"] == "3")
}

func pickupOffer(store: String, audience: Audience, price: Int) -> Offer {
    sampleOffer(price: price, audience: audience, audienceQuote: audience == .women ? "women's" : "men's",
        context: OfferContext(seller: "Fixture shop", store: store, fulfilment: "pickup", terms: "single pack"))
}

@Test func storeCaseAndWhitespaceKeepOneIdentityAndPreserveSourceDisplay() {
    let upper = "20321 SUSAN LESLIE DR, ASHBURN, VA 20147"
    let mixed = "  20321   SUSAN LESLIE DR, Ashburn, VA 20147\n"
    let a = pickupOffer(store: upper, audience: .women, price: 1699)
    let b = pickupOffer(store: mixed, audience: .men, price: 1149)
    let result = ReviewedMatcher().compare(product: sampleProduct(), scanned: a, alternative: b, now: checked)
    #expect(!result.differentStores)
    #expect(result.contextWarning == nil)
    #expect(result.presentation(at: checked) == .verifiedPremium)
    #expect(result.alternative?.context.store == mixed)
    #expect(a.identityKey == pickupOffer(store: mixed, audience: .women, price: 1699).identityKey)
    let other = pickupOffer(store: upper.replacingOccurrences(of: "20147", with: "20148"), audience: .men, price: 1149)
    let conflict = ReviewedMatcher().compare(product: sampleProduct(), scanned: a, alternative: other, now: checked)
    #expect(conflict.presentation(at: checked) == .conditionalGap)
}

@Test func repeatedStoreSpellingCannotAddSavingsAfterRelaunch() async throws {
    let url = temporaryStoreURL()
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    let upper = "20321 SUSAN LESLIE DR, ASHBURN, VA 20147"
    let mixed = "20321  SUSAN LESLIE DR, Ashburn, VA 20147"
    func pair(_ store: String) -> Comparison {
        ReviewedMatcher().compare(product: sampleProduct(), scanned: pickupOffer(store: store, audience: .women, price: 1699),
            alternative: pickupOffer(store: store, audience: .men, price: 1149), now: checked)
    }
    let first = try FileDodgeStore(fileURL: url)
    _ = try await first.save(pair(upper), at: checked)
    let reopened = try FileDodgeStore(fileURL: url)
    let result = try await reopened.save(pair(mixed), at: checked)
    guard case .alreadySaved = result else { Issue.record("Store spelling counted the same pair twice"); return }
    #expect(try await reopened.items().count == 1)
    #expect(try await reopened.totalPotentialSavingsCents() == 550)
}

@Test func legacyStoreSpellingCollisionsKeepTheEarliestMoneySnapshot() async throws {
    let url = temporaryStoreURL()
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    let store = try FileDodgeStore(fileURL: url)
    let upper = "20321 SUSAN LESLIE DR, ASHBURN, VA 20147"
    let pair = ReviewedMatcher().compare(product: sampleProduct(), scanned: pickupOffer(store: upper, audience: .women, price: 1699),
        alternative: pickupOffer(store: upper, audience: .men, price: 1149), now: checked)
    _ = try await store.save(pair, at: checked)
    var document = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    let first = try #require((document["items"] as? [[String: Any]])?.first)
    var second = first
    second["id"] = "legacy distinct store spelling"
    second["savedAt"] = try #require(first["savedAt"] as? Double) + 10
    var comparison = try #require(second["comparison"] as? [String: Any])
    for role in ["scanned", "alternative"] {
        var offer = try #require(comparison[role] as? [String: Any])
        var context = try #require(offer["context"] as? [String: Any])
        context["store"] = "20321  SUSAN LESLIE DR, Ashburn, VA 20147"
        offer["context"] = context
        comparison[role] = offer
    }
    second["comparison"] = comparison
    document["items"] = [second, first]
    let data = try JSONSerialization.data(withJSONObject: document)
    try data.write(to: url)
    let reopened = try FileDodgeStore(fileURL: url)
    let history = try await reopened.items()
    #expect(history.count == 1)
    #expect(history.first?.savedAt == checked)
    #expect(history.first?.comparison.scanned?.context.store == upper)
    #expect(try await reopened.totalPotentialSavingsCents() == 550)
    #expect(try Data(contentsOf: url) == data)
}

@Test(arguments: [("disposable", "cartridge"), ("cartridge", "disposable"), ("unknown", "disposable"), ("unknown", "unknown")])
func matchedUnitLabelsCannotMixRazorFormats(formats: (String, String)) {
    let a = sampleOffer(specs: ProductSpecs(category: "razor", format: formats.0, attributes: commonSpecs.attributes))
    let b = sampleOffer(price: 1149, audience: .men,
        specs: ProductSpecs(category: "razor", format: formats.1, attributes: commonSpecs.attributes), audienceQuote: "men's")
    let result = ReviewedMatcher().compare(product: sampleProduct(), scanned: a, alternative: b, now: checked)
    guard case .cannotCompare = result.verdict else { Issue.record("Identical unit labels masked incompatible or unknown product format"); return }
    #expect(result.presentation(at: checked) == .unresolved)
    #expect(!result.canSave(at: checked))
}

@Test func missingCounterpartKitEvidenceCannotUseTheScannedContents() {
    let a = kitOffer(), b = kitOffer(handles: nil, cartridges: nil, audience: .men, price: 1399)
    let result = ReviewedMatcher().compare(product: kitProduct(), scanned: a, alternative: b, now: checked)
    guard case .cannotCompare = result.verdict else { Issue.record("Only one side has evidenced kit contents"); return }
    #expect(result.presentation(at: checked) == .unresolved)
    #expect(!result.canSave(at: checked))
}
