import Foundation
import Testing
@testable import PinkTaxCore

@Test func quantityKeepsExactDecimalsAndDistinctDimensions() throws {
    let oz = try #require(Quantity(amount: "2.60", kind: .oz))
    #expect(oz.text == "2.6")
    #expect(oz == Quantity(amount: "2.6", kind: .oz))
    #expect(oz != Quantity(amount: "2.6", kind: .flOz))
    #expect(Quantity(amount: "7.0", kind: .count)?.count == 7)
    #expect(Quantity(amount: "2.6", kind: .count) == nil)
    let data = try JSONEncoder().encode(oz)
    let encoded = try #require(JSONSerialization.jsonObject(with: data) as? [String: String])
    #expect(encoded["amount"] == "2.6")
    #expect(try JSONDecoder().decode(Quantity.self, from: data) == oz)
}

@Test func quantityCannotSilentlyRoundOrParseAUnitSuffix() {
    for text in ["", "0", "-1", "NaN", "1e-3", "2.6 oz", "1,000", "2.600000000000000000000000000000000000000001", "0.0000000001"] {
        #expect(Quantity(amount: text, kind: .oz) == nil)
    }
    #expect(Quantity(amount: "0.000000001", kind: .oz)?.text == "0.000000001")
}

func sizedProduct(amount: String = "2.6", kind: QuantityKind = .oz, audience: Audience = .men) -> ProductIdentity {
    ProductIdentity(brand: "Degree", name: "Degree", variant: "Regular", unitCount: nil, unitName: kind == .oz ? "oz" : "fl oz",
        marketedTo: audience, audienceEvidence: audience == .men ? Evidence(quote: "Men's", source: "fixture photo") : nil,
        quantity: Quantity(amount: amount, kind: kind))
}
func sizedOffer(price: Int = 779, amount: String = "2.6", kind: QuantityKind = .oz, audience: Audience = .men,
                family: String = "Degree", category: String = "deodorant", form: String = "stick") -> Offer {
    let title = audience == .men ? "Degree Men's Original" : (audience == .women ? "Degree Women's Original" : "Degree Original")
    let url = URL(string: "https://example.com/degree/\(audience.rawValue)")!
    return Offer(title: title, retailer: "Fixture shop", sku: audience.rawValue, url: url, priceCents: price, unitCount: nil,
        availability: .inStock, context: OfferContext(seller: "Fixture shop", fulfilment: "online shipping", terms: "single pack", market: "synthetic test market"),
        observedAt: checked, evidence: OfferEvidence(brand: family, selectedVariant: "Regular", variantVerified: true,
            unitName: kind == .oz ? "oz" : "fl oz", quantityVerified: true,
            specs: ProductSpecs(category: category, format: form), marketedTo: audience,
            audienceEvidence: Evidence(quote: title, source: url.absoluteString), source: url.absoluteString, details: title,
            quantity: Quantity(amount: amount, kind: kind), brandFamily: family))
}

@Test func equalWeightCanCompareAndNameMensHigherPriceInEitherScanDirection() throws {
    let men = sizedOffer(), unmarked = sizedOffer(price: 649, audience: .unmarked)
    let forward = ReviewedMatcher().compare(product: sizedProduct(), scanned: men, alternative: unmarked, now: checked)
    #expect(forward.verdict == .premium)
    #expect(forward.presentation(at: checked) == .verifiedPremium)
    #expect(forward.gap?.amount == Quantity(amount: "2.6", kind: .oz))
    #expect(forward.direction == .scannedMore)
    #expect(forward.higherPricedOffer?.evidence.marketedTo == .men)
    #expect(abs((forward.higherPricedPercent ?? 0) - 20.03081664) < 0.000001)
    let reverse = ReviewedMatcher().compare(product: sizedProduct(audience: .unmarked), scanned: unmarked, alternative: men, now: checked)
    #expect(reverse.verdict == .cheaper)
    #expect(reverse.direction == .alternativeMore)
    #expect(reverse.higherPricedOffer?.evidence.marketedTo == .men)
    #expect(reverse.lowerPricedOffer?.evidence.marketedTo == .unmarked)
    #expect(abs((reverse.higherPricedPercent ?? 0) - 20.03081664) < 0.000001)
    #expect((reverse.gap?.percent ?? 0) < 0)
    #expect(!reverse.canSave(at: checked))
}

@Test func unequalWeightIsConditionalAndWeightNeverEqualsFluidVolume() throws {
    let a = sizedOffer(price: 479, amount: "2.3", audience: .women)
    let b = sizedOffer(price: 349, amount: "3", audience: .men)
    let result = ReviewedMatcher().compare(product: sizedProduct(amount: "2.3", audience: .women), scanned: a, alternative: b, now: checked)
    let gap = try #require(result.unitGap)
    #expect(gap.unitName == "oz")
    #expect(gap.scanned.amount == Quantity(amount: "2.3", kind: .oz))
    #expect(gap.alternative.amount == Quantity(amount: "3", kind: .oz))
    #expect(result.presentation(at: checked) == .conditionalUnitGap)
    #expect(!result.canSave(at: checked))
    let volume = sizedOffer(price: 349, amount: "3", kind: .flOz, audience: .men)
    let incompatible = ReviewedMatcher().compare(product: sizedProduct(amount: "2.3", audience: .women), scanned: a, alternative: volume, now: checked)
    guard case .cannotCompare = incompatible.verdict else { Issue.record("Net weight and fluid volume were equated"); return }
    #expect(incompatible.unitGap == nil)
}

@Test func equalFluidVolumeAndUnitPricesUseVolumeLabel() throws {
    let a = sizedOffer(price: 999, amount: "18", kind: .flOz, category: "body wash", form: "gel")
    let b = sizedOffer(price: 1299, amount: "28", kind: .flOz, audience: .unmarked, category: "body wash", form: "gel")
    let result = ReviewedMatcher().compare(product: sizedProduct(amount: "18", kind: .flOz), scanned: a, alternative: b, now: checked)
    #expect(result.unitGap?.unitName == "fl oz")
    #expect(result.presentation(at: checked) == .conditionalUnitGap)
    #expect(!result.canSave(at: checked))
}

@Test func unmarkedIsListingEvidenceAndRequiresTheSameBrandFamily() {
    let a = sizedOffer(), b = sizedOffer(price: 649, audience: .unmarked, family: "Other")
    let wrongFamily = ReviewedMatcher().compare(product: sizedProduct(), scanned: a, alternative: b, now: checked)
    guard case .cannotCompare = wrongFamily.verdict else { Issue.record("Unmarked comparison crossed brand families"); return }
    let unknown = sizedOffer(price: 649, audience: .unknown)
    let missing = ReviewedMatcher().compare(product: sizedProduct(), scanned: a, alternative: unknown, now: checked)
    guard case .cannotCompare = missing.verdict else { Issue.record("Unknown became unmarked"); return }
}

@Test func sizedSavingsSurviveFileReloadWithoutInventingACount() async throws {
    let url = temporaryStoreURL()
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    let store = try FileDodgeStore(fileURL: url)
    let pair = ReviewedMatcher().compare(product: sizedProduct(), scanned: sizedOffer(), alternative: sizedOffer(price: 649, audience: .unmarked), now: checked)
    let result = try await store.save(pair, at: checked)
    guard case .saved = result else { Issue.record("Verified equal-size saving did not persist"); return }
    let reopened = try FileDodgeStore(fileURL: url)
    #expect(try await reopened.totalPotentialSavingsCents() == 130)
    #expect(try await reopened.items().first?.comparison.scanned?.quantity == Quantity(amount: "2.6", kind: .oz))
}

@Test func sameLegacyCountWithDifferentNetAmountsCannotSave() async throws {
    let a = sizedOffer(amount: "2.6"), b = sizedOffer(price: 649, amount: "3", audience: .unmarked)
    func onePack(_ offer: Offer) -> Offer {
        Offer(title: offer.title, retailer: offer.retailer, sku: offer.sku, url: offer.url, priceCents: offer.priceCents,
            unitCount: 1, availability: offer.availability, context: offer.context, observedAt: offer.observedAt, evidence: offer.evidence)
    }
    let result = ReviewedMatcher().compare(product: sizedProduct(), scanned: onePack(a), alternative: onePack(b), now: checked)
    #expect(result.gap == nil)
    #expect(result.presentation(at: checked) == .conditionalUnitGap)
    #expect(!result.canSave(at: checked))
    let store = FakeDodgeStore()
    let saved = try await store.save(result, at: checked)
    guard case .rejected = saved else { Issue.record("Same pack count concealed different net amounts"); return }
    #expect(try await store.items().isEmpty)
}

@Test func ladyLabelCountsAsWomenWithoutColorInference() {
    let base = sizedOffer(audience: .women, family: "Speed Stick")
    let title = "Lady Speed Stick Shower Fresh"
    let a = Offer(title: title, retailer: base.retailer, sku: base.sku, url: base.url, priceCents: base.priceCents,
        unitCount: nil, availability: base.availability, context: base.context, observedAt: base.observedAt,
        evidence: OfferEvidence(brand: "Lady Speed Stick", selectedVariant: "Regular", variantVerified: true, unitName: "oz",
            quantityVerified: true, specs: base.evidence.specs, marketedTo: .women,
            audienceEvidence: Evidence(quote: title, source: base.url.absoluteString), source: base.url.absoluteString,
            details: title, quantity: base.quantity, brandFamily: "Speed Stick"))
    let b = sizedOffer(price: 649, audience: .men, family: "Speed Stick")
    let result = ReviewedMatcher().compare(product: sizedProduct(audience: .women), scanned: a, alternative: b, now: checked)
    #expect(result.verdict == .premium)
    #expect(result.higherPricedOffer?.evidence.marketedTo == .women)
}

@Test func historicalSizedAmountsMustStillMatchOnReload() async throws {
    let url = temporaryStoreURL()
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    let store = try FileDodgeStore(fileURL: url)
    let pair = ReviewedMatcher().compare(product: sizedProduct(), scanned: sizedOffer(), alternative: sizedOffer(price: 649, audience: .unmarked), now: checked)
    _ = try await store.save(pair, at: checked)
    var document = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    var items = try #require(document["items"] as? [[String: Any]])
    var comparison = try #require(items[0]["comparison"] as? [String: Any])
    var alternative = try #require(comparison["alternative"] as? [String: Any])
    var evidence = try #require(alternative["evidence"] as? [String: Any])
    evidence["quantity"] = ["amount": "3", "kind": "oz"]
    alternative["evidence"] = evidence
    comparison["alternative"] = alternative
    items[0]["comparison"] = comparison
    document["items"] = items
    let data = try JSONSerialization.data(withJSONObject: document)
    try data.write(to: url)
    #expect(throws: (any Error).self) { try FileDodgeStore(fileURL: url) }
    #expect(try Data(contentsOf: url) == data)
}

@Test func genericCategoriesRemainDistinctEvenAtEqualSizes() {
    let a = sizedOffer(), b = sizedOffer(price: 649, audience: .unmarked, category: "body wash", form: "gel")
    let result = ReviewedMatcher().compare(product: sizedProduct(), scanned: a, alternative: b, now: checked)
    guard case .cannotCompare = result.verdict else { Issue.record("Equal ounces masked incompatible categories"); return }
    #expect(result.unitGap == nil && result.unitPrices == nil)
}

@Test func unitPriceCannotDecodeInvalidMoneyAndOfferMathIsOwnedByCore() throws {
    #expect(sizedOffer().unitPrice?.amount == Quantity(amount: "2.6", kind: .oz))
    #expect(sizedOffer().unitPriceUnitName == "oz")
    #expect(abs((sizedOffer().unitPrice?.centsPerUnit ?? 0) - 299.61538461538) < 0.000001)
    let invalid = Data(#"{"priceCents":-1,"amount":{"amount":"2.6","kind":"oz"}}"#.utf8)
    #expect(throws: (any Error).self) { try JSONDecoder().decode(UnitPrice.self, from: invalid) }
}

@Test func resolvedFormPreservesExplicitQuantityAndFormEvidence() throws {
    let quantity = try #require(Quantity(amount: "2", kind: .count))
    let product = ProductIdentity(brand: "FixtureCo", name: "Sensitive razor", unitCount: 2, unitName: "razor", quantity: quantity)
    let evidence = Evidence(quote: "two disposable razors", source: "https://example.com/product/W")
    let resolved = try #require(ResolvedForm(count: 2, unit: "razor", specs: commonSpecs, evidence: evidence).applying(to: product))
    #expect(resolved.quantity == quantity)
    #expect(resolved.formEvidence == evidence)
    #expect(resolved.id == product.id)
}
