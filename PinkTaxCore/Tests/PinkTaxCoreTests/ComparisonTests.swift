import Foundation
import Testing
@testable import PinkTaxCore

let checked = Date(timeIntervalSince1970: 1_800_000_000)
let commonSpecs = ProductSpecs(category: "razor", format: "disposable", attributes: ["blades": "3", "intendedUse": "body", "head": "pivoting with strip"])

func sampleProduct(count: Int = 7) -> ProductIdentity {
    ProductIdentity(id: "synthetic", brand: "FixtureCo", name: "Synthetic sensitive razor", variant: "Sensitive", unitCount: count,
                    unitName: "razor", marketedTo: .women, audienceEvidence: Evidence(quote: "women's", source: "fixture label"), specs: commonSpecs)
}

func sampleOffer(price: Int? = 1699, count: Int? = 7, audience: Audience = .women,
                 specs: ProductSpecs? = commonSpecs, brand: String? = "FixtureCo", variant: String? = "Sensitive",
                 verified: Bool = true, audienceQuote: String = "women's", retailer: String = "Fixture shop",
                 context: OfferContext? = nil, observedAt: Date? = checked, availability: Availability = .inStock,
                 currency: String = "USD", sku: String? = nil, unit: String? = "razor") -> Offer {
    let key = sku ?? (audience == .women ? "W" : "M")
    let url = URL(string: "https://example.com/product/\(key)")!
    return Offer(title: "Synthetic \(audience.rawValue) razor", retailer: retailer, sku: key, url: url,
                 priceCents: price, currency: currency, unitCount: count, availability: availability,
                 context: context ?? OfferContext(seller: "Fixture shop", fulfilment: "online shipping", terms: "single pack", market: "synthetic test market"),
                 observedAt: observedAt,
                 evidence: OfferEvidence(brand: brand, selectedVariant: variant, variantVerified: verified,
                                         unitName: unit, quantityVerified: verified, specs: specs, marketedTo: audience,
                                         audienceEvidence: Evidence(quote: audienceQuote, source: url.absoluteString), source: url.absoluteString))
}


func sampleJudgment(_ a: Offer, _ b: Offer, status: SuitabilityStatus = .comparable) -> SuitabilityJudgment {
    SuitabilityJudgment(scannedKey: a.suitabilityKey, alternativeKey: b.suitabilityKey, status: status,
        statedUse: "Body shaving", sharedFeatures: ["disposable three-blade razor for stated use"],
        materialDifferences: ["fixture differences considered"], reason: "Synthetic test judgment only",
        evidence: [Evidence(quote: a.title, source: a.evidence.source), Evidence(quote: b.title, source: b.evidence.source)])
}

struct ReviewedMatcher {
    func compare(product: ProductIdentity, scanned: Offer?, alternative: Offer?, now: Date) -> Comparison {
        let judgment = scanned.flatMap { a in alternative.map { sampleJudgment(a, $0) } }
        return DeterministicTwinMatcher().compare(product: product, scanned: scanned, alternative: alternative, suitability: judgment, now: now)
    }
    func match(product: ProductIdentity, offers: [Offer], now: Date) -> Comparison {
        let judgments = offers.flatMap { a in offers.filter { $0.id != a.id }.map { sampleJudgment(a, $0) } }
        return DeterministicTwinMatcher().match(product: product, offers: offers, suitability: judgments, now: now)
    }
}

func syntheticComparison() -> Comparison {
    ReviewedMatcher().compare(product: sampleProduct(), scanned: sampleOffer(),
                                      alternative: sampleOffer(price: 1149, audience: .men, audienceQuote: "men's"), now: checked)
}

@Test func equalControlUsesValidatedDealworthyPair() {
    let product = FixtureCatalog.products[1]
    let offers = FixtureCatalog.offers(for: product, observedAt: checked)
    let result = ReviewedMatcher().match(product: product, offers: offers.reversed(), now: checked)
    #expect(result.verdict == .equal)
    #expect(result.gap?.packDifferenceCents == 0)
    #expect(result.scanned?.sku == "A-1003954751")
}

@Test(arguments: [(229, 12, 119, 5), (119, 5, 229, 12), (200, 4, 400, 8)])
func unequalPackIsInconclusiveEvenOnUnitTie(pair: (Int, Int, Int, Int)) {
    let (aPrice, aCount, bPrice, bCount) = pair
    let result = ReviewedMatcher().compare(product: sampleProduct(count: aCount),
        scanned: sampleOffer(price: aPrice, count: aCount), alternative: sampleOffer(price: bPrice, count: bCount, audience: .men, audienceQuote: "men's"), now: checked)
    guard case .inconclusive = result.verdict else { Issue.record("Unequal packs must be inconclusive: \(result.verdict)"); return }
    #expect(result.gap == nil)
}

@Test func syntheticMatchedPremiumAndCheaperKeepDirection() {
    let result = syntheticComparison()
    #expect(result.verdict == .premium)
    #expect(result.gap?.packDifferenceCents == 550)
    #expect(abs((result.gap?.percent ?? 0) - 47.8677101828) < 0.000001)
    let cheaper = ReviewedMatcher().compare(product: sampleProduct(), scanned: sampleOffer(price: 369),
        alternative: sampleOffer(price: 389, audience: .men, audienceQuote: "men's"), now: checked)
    #expect(cheaper.verdict == .cheaper)
    #expect(cheaper.gap?.packDifferenceCents == -20)
    #expect(abs((cheaper.gap?.percent ?? 0) + 5.1413881748) < 0.000001)
    let reverseProduct = ProductIdentity(brand: "FixtureCo", name: "Synthetic men's", variant: "Sensitive", unitCount: 7,
        unitName: "razor", marketedTo: .men, audienceEvidence: Evidence(quote: "men's", source: "fixture"), specs: commonSpecs)
    let reverse = ReviewedMatcher().compare(product: reverseProduct, scanned: result.alternative, alternative: result.scanned, now: checked)
    #expect(reverse.verdict == .cheaper)
    #expect(reverse.gap?.packDifferenceCents == -550)
    #expect(abs((reverse.gap?.percent ?? 0) + 32.3719835197) < 0.000001)
}

@Test func walgreensRawMathDoesNotEstablishComparability() throws {
    let math = try #require(UnitPriceMath.gap(scannedPriceCents: 1699, scannedCount: 7, alternativePriceCents: 1149, alternativeCount: 7, unitName: "razor"))
    #expect(math.packDifferenceCents == 550)
    #expect(abs(math.percent - 47.8677101828) < 0.000001)
    let product = FixtureCatalog.products[0]
    let offers = FixtureCatalog.offers(for: product, observedAt: checked)
    let result = DeterministicTwinMatcher().match(product: product, offers: offers, now: checked)
    guard case .cannotCompare = result.verdict else { Issue.record("Unresolved intended use is not a verified premium"); return }
    #expect(!result.canSave(at: checked))
}

@Test func suitabilityJudgmentControlsDifferencesBeforePriceOrPackMath() {
    let a = sampleOffer()
    let different = ProductSpecs(category: "razor", format: "disposable", attributes: ["blades": "3", "intendedUse": "face", "head": "trimmer"])
    let b = sampleOffer(price: 1149, audience: .men, specs: different, audienceQuote: "men's")
    let matcher = DeterministicTwinMatcher()
    let unsupported = matcher.compare(product: sampleProduct(), scanned: a, alternative: b, now: checked)
    guard case .cannotCompare = unsupported.verdict else { Issue.record("Missing suitability must fail"); return }
    let approved = matcher.compare(product: sampleProduct(), scanned: a, alternative: b, suitability: sampleJudgment(a, b), now: checked)
    #expect(approved.verdict == .premium)
    #expect(approved.canSave(at: checked))
    let conditional = matcher.compare(product: sampleProduct(), scanned: a, alternative: b,
        suitability: sampleJudgment(a, b, status: .conditional), now: checked)
    guard case .inconclusive = conditional.verdict else { Issue.record("Conditional is not verified"); return }
    #expect(!conditional.canSave(at: checked))
    let bulk = sampleOffer(price: 100, count: 3, audience: .men, specs: different, audienceQuote: "men's")
    let insufficient = matcher.compare(product: sampleProduct(), scanned: a, alternative: bulk,
        suitability: sampleJudgment(a, bulk, status: .insufficient), now: checked)
    guard case .cannotCompare = insufficient.verdict else { Issue.record("Suitability must precede pack math"); return }
    let p = FixtureCatalog.products[2]
    let upup = matcher.match(product: p, offers: FixtureCatalog.offers(for: p, observedAt: checked), now: checked)
    guard case .cannotCompare = upup.verdict else { Issue.record("No model judgment for trimmer vs halo"); return }
}

@Test func suitabilityIsPriceBlindAndBoundToEvidence() throws {
    let a = sampleOffer(), b = sampleOffer(price: 1149, audience: .men, audienceQuote: "men's")
    let request = SuitabilityRequest(intendedUse: "Body shaving", scanned: a, alternative: b)
    let json = try #require(String(data: JSONEncoder().encode(request), encoding: .utf8))
    #expect(!json.contains("priceCents"))
    #expect(!json.contains("1699"))
    let changed = sampleOffer(price: 1149, audience: .men, specs: ProductSpecs(category: "razor", format: "disposable", attributes: ["blades": "3", "head": "changed shape", "intendedUse": "body"]), audienceQuote: "men's")
    let result = DeterministicTwinMatcher().compare(product: sampleProduct(), scanned: a, alternative: changed,
        suitability: sampleJudgment(a, b), now: checked)
    guard case .cannotCompare = result.verdict else { Issue.record("Changed evidence reused suitability approval"); return }
}

@Test func missingAndConflictingEvidenceCannotCompare() {
    let invalid = [
        sampleOffer(price: nil), sampleOffer(price: 0), sampleOffer(price: -1), sampleOffer(count: nil),
        sampleOffer(count: 0), sampleOffer(brand: nil), sampleOffer(variant: nil), sampleOffer(verified: false),
        sampleOffer(audienceQuote: ""), sampleOffer(availability: .outOfStock), sampleOffer(currency: "EUR"),
        sampleOffer(unit: nil)
    ]
    for scanned in invalid {
        let result = ReviewedMatcher().compare(product: sampleProduct(), scanned: scanned,
            alternative: sampleOffer(price: 1149, audience: .men, audienceQuote: "men's"), now: checked)
        guard case .cannotCompare = result.verdict else { Issue.record("Accepted invalid scanned evidence: \(scanned)"); continue }
        #expect(result.gap == nil)
    }
    let missing = ReviewedMatcher().compare(product: sampleProduct(), scanned: nil, alternative: nil, now: checked)
    guard case .cannotCompare = missing.verdict else { Issue.record("Invented missing offers"); return }
    #expect(missing.scanned == nil && missing.alternative == nil)
}

@Test func counterpartEvidenceAndContextAreValidatedIndependently() {
    let badAlternatives = [
        sampleOffer(price: 1149, audience: .unknown), sampleOffer(price: 1149, audience: .women, sku: "another-womens"),
        sampleOffer(price: 1149, audience: .men, verified: false, audienceQuote: "men's"),
        sampleOffer(price: 1149, audience: .men, audienceQuote: ""),
        sampleOffer(price: 1149, audience: .men, audienceQuote: "men's", retailer: "Other shop"),
        sampleOffer(price: 1149, audience: .men, audienceQuote: "men's", context: OfferContext(seller: "Fixture shop", store: "Store 2", fulfilment: "pickup", terms: "single pack")),
        sampleOffer(price: 1149, audience: .men, audienceQuote: "men's", context: OfferContext(seller: "Fixture shop", fulfilment: "online shipping", terms: "membership")),
        sampleOffer(price: 1149, audience: .men, audienceQuote: "men's", sku: "W")
    ]
    for alternative in badAlternatives {
        let result = ReviewedMatcher().compare(product: sampleProduct(), scanned: sampleOffer(), alternative: alternative, now: checked)
        guard case .cannotCompare = result.verdict else { Issue.record("Accepted invalid alternative: \(alternative)"); continue }
    }
    let limited = ReviewedMatcher().compare(product: sampleProduct(), scanned: sampleOffer(availability: .limitedAvailability),
        alternative: sampleOffer(price: 1149, audience: .men, audienceQuote: "men's"), now: checked)
    #expect(limited.verdict == .premium)
}

@Test func pairingRequiresTheExactScannedVariantAndPrefersComparablePack() {
    let own = sampleOffer()
    let bulk = sampleOffer(price: 1000, count: 20, audience: .men, audienceQuote: "men's", sku: "bulk")
    let twin = sampleOffer(price: 1149, audience: .men, audienceQuote: "men's")
    let matcher = ReviewedMatcher()
    let comparison = matcher.match(product: sampleProduct(), offers: [bulk, twin, own], now: checked)
    #expect(comparison.verdict == .premium)
    #expect(comparison.alternative?.sku == "M")
    let mismatch = matcher.match(product: sampleProduct(), offers: [sampleOffer(variant: "Other line"), twin], now: checked)
    guard case .cannotCompare = mismatch.verdict else { Issue.record("Matched wrong scanned variant"); return }
    #expect(mismatch.scanned == nil)
}

@Test func mathRejectsInvalidAndOverflowInputs() {
    #expect(UnitPriceMath.gap(scannedPriceCents: 1, scannedCount: 0, alternativePriceCents: 1, alternativeCount: 1, unitName: "razor") == nil)
    #expect(UnitPriceMath.gap(scannedPriceCents: Int.max, scannedCount: 2, alternativePriceCents: 1, alternativeCount: 2, unitName: "razor") == nil)
    #expect(UnitPriceMath.gap(scannedPriceCents: 1, scannedCount: 1, alternativePriceCents: 0, alternativeCount: 1, unitName: "razor") == nil)
}

@Test(arguments: [(0.0, Freshness.fresh), (899.0, .fresh), (900.0, .saved), (86399.0, .saved), (86400.0, .historical), (-1.0, .unknown)])
func freshnessUsesExactBoundariesAndRejectsClockRollback(value: (Double, Freshness)) {
    let offer = sampleOffer(observedAt: checked.addingTimeInterval(-value.0))
    #expect(FreshnessPolicy.freshness(of: offer, at: checked) == value.1)
}

@Test func pairUsesOlderObservationAndSavingRechecksTime() {
    let matcher = ReviewedMatcher()
    let comparison = matcher.compare(product: sampleProduct(), scanned: sampleOffer(),
        alternative: sampleOffer(price: 1149, audience: .men, audienceQuote: "men's", observedAt: checked.addingTimeInterval(-899)), now: checked)
    #expect(comparison.observedAt == checked.addingTimeInterval(-899))
    #expect(comparison.canSave(at: checked))
    #expect(!comparison.canSave(at: checked.addingTimeInterval(1)))
    #expect(FreshnessPolicy.freshness(of: comparison, at: checked.addingTimeInterval(1)) == .saved)
    #expect(FreshnessPolicy.freshness(of: sampleOffer(observedAt: nil), at: checked) == .unknown)
}

@Test func explicitScannedRolePreservesRawBrandsAndOnlyJudgesEligiblePairs() {
    let product = FixtureCatalog.products[0]
    let own = sampleOffer(brand: "Gillette Venus", variant: "Venus Sensitive women's selected 7ct")
    let twin = sampleOffer(price: 1149, audience: .men, brand: "Gillette Sensor3", variant: "Sensor3 Sensitive selected 7ct", audienceQuote: "men's")
    let wrongStore = sampleOffer(price: 100, audience: .men, audienceQuote: "men's", retailer: "Other shop", sku: "other")
    let matcher = DeterministicTwinMatcher()
    let lookup = OfferLookupUpdate(phase: .completed, offers: [wrongStore, twin, own], selection: OfferSelection(scanned: own, alternatives: [wrongStore, twin]))
    let requests = matcher.suitabilityRequests(product: product, lookup: lookup, intendedUse: "Body shaving")
    #expect(requests.count == 1)
    #expect(requests.first?.scanned.evidence.brand == "Gillette Venus")
    #expect(requests.first?.alternative.evidence.brand == "Gillette Sensor3")
    let result = matcher.match(product: product, lookup: lookup, suitability: [sampleJudgment(own, twin)], now: checked)
    #expect(result.verdict == .premium)
    #expect(result.scanned?.sku == "W")
    let rescanned = ProductIdentity(id: "new-scan", brand: "Gillette", name: product.name, variant: "Another vision wording",
        unitCount: 7, unitName: "razor", marketedTo: .women, audienceEvidence: product.audienceEvidence)
    let next = matcher.match(product: rescanned, lookup: lookup, suitability: [sampleJudgment(own, twin)], now: checked)
    #expect(next.verdict == .premium)
}

@Test func audienceContrastIsIndependentOfDistinctSKUValidation() {
    let a = sampleOffer(), b = sampleOffer(price: 100, audience: .women, sku: "different-womens")
    let result = ReviewedMatcher().compare(product: sampleProduct(), scanned: a, alternative: b, now: checked)
    guard case .cannotCompare(let reason) = result.verdict else { Issue.record("Same audience reported as a gender comparison"); return }
    #expect(reason.contains("audience"))
}

@Test func lowestPriceAmongSuitableEqualPacksWins() {
    let a = sampleOffer(), b = sampleOffer(price: 1149, audience: .men, audienceQuote: "men's", sku: "lower")
    let higher = sampleOffer(price: 1499, audience: .men, audienceQuote: "men's", sku: "higher")
    let result = ReviewedMatcher().match(product: sampleProduct(), offers: [higher, a, b], now: checked)
    #expect(result.alternative?.sku == "lower")
    #expect(result.gap?.packDifferenceCents == 550)
}
