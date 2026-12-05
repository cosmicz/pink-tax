import Foundation
import Testing
@testable import PinkTaxCore

func disposableUnitPair(scannedPrice: Int = 1199, scannedCount: Int = 2, alternativePrice: Int = 1099,
                        alternativeCount: Int = 3, status: SuitabilityStatus = .comparable) -> Comparison {
    let a = sampleOffer(price: scannedPrice, count: scannedCount)
    let b = sampleOffer(price: alternativePrice, count: alternativeCount, audience: .men, audienceQuote: "men's")
    return DeterministicTwinMatcher().compare(product: sampleProduct(count: scannedCount), scanned: a, alternative: b,
        suitability: sampleJudgment(a, b, status: status), now: checked)
}

@Test(arguments: [(1199, 2, 1099, 3, 63.64877161), (229, 12, 119, 5, -19.81792717), (119, 5, 229, 12, 24.71615721), (200, 4, 400, 8, 0.0)])
func unequalDisposablePacksKeepExactPricesCountsAndDirection(values: (Int, Int, Int, Int, Double)) throws {
    let result = disposableUnitPair(scannedPrice: values.0, scannedCount: values.1, alternativePrice: values.2, alternativeCount: values.3)
    let observation = try #require(result.unitGap)
    #expect(observation.scanned.priceCents == values.0)
    #expect(observation.scanned.quantity == values.1)
    #expect(observation.alternative.priceCents == values.2)
    #expect(observation.alternative.quantity == values.3)
    #expect(abs(observation.percent - values.4) < 0.000001)
    #expect(observation.unitName == "razor")
    #expect(result.gap == nil)
    #expect(result.presentation(at: checked) == .conditionalUnitGap)
    #expect(!result.canSave(at: checked))
    guard case .inconclusive = result.verdict else { Issue.record("A unit observation is not a like-for-like premium"); return }
}

@Test func halfCentUnitPricesAreNotRoundedBeforeThePercentage() throws {
    let observation = try #require(disposableUnitPair().unitGap)
    #expect(observation.scanned.centsPerUnit == 599.5)
    #expect(abs(observation.alternative.centsPerUnit - 366.3333333333333) < 0.0000001)
    #expect(abs(observation.differenceCentsPerUnit - 233.1666666666667) < 0.0000001)
    #expect(abs(observation.percent - 63.648771610555) < 0.000001)
}

@Test func conditionalSuitabilityKeepsTheConditionOnTheUnitObservation() throws {
    let result = disposableUnitPair(status: .conditional)
    #expect(result.unitGap == nil)
    #expect(result.unitPrices != nil)
    #expect(result.presentation(at: checked) == .conditionalUnitPrices)
    #expect(result.suitability?.status == .conditional)
    guard case .inconclusive(let reason) = result.verdict else { Issue.record("Conditional fit became verified"); return }
    #expect(reason.contains("Synthetic test judgment only"))
    #expect(!result.canSave(at: checked))
}

@Test func missingAndInsufficientJudgmentCannotCreateUnitObservations() {
    let a = sampleOffer(price: 1199, count: 2), b = sampleOffer(price: 1099, count: 3, audience: .men, audienceQuote: "men's")
    for judgment in [nil, sampleJudgment(a, b, status: .insufficient)] {
        let result = DeterministicTwinMatcher().compare(product: sampleProduct(count: 2), scanned: a, alternative: b, suitability: judgment, now: checked)
        #expect(result.unitGap == nil)
        #expect(result.presentation(at: checked) == .unresolved)
    }
}

@Test func cartridgesAndKitsNeverReceivePerRazorObservations() {
    let cartridgeProduct = ProductIdentity(brand: "FixtureCo", name: "Cartridge refill", variant: "Sensitive", unitCount: 2,
        unitName: "cartridge", marketedTo: .women, audienceEvidence: sampleProduct().audienceEvidence)
    let specs = ProductSpecs(category: "razor", format: "cartridge", attributes: commonSpecs.attributes)
    let a = sampleOffer(price: 1199, count: 2, specs: specs, unit: "cartridge")
    let b = sampleOffer(price: 1099, count: 3, audience: .men, specs: specs, audienceQuote: "men's", unit: "cartridge")
    let cartridge = ReviewedMatcher().compare(product: cartridgeProduct, scanned: a, alternative: b, now: checked)
    #expect(cartridge.unitGap == nil)
    #expect(cartridge.presentation(at: checked) != .conditionalUnitGap)
    let first = kitOffer(), base = kitOffer(audience: .men, price: 1399)
    let bulk = Offer(title: base.title, retailer: base.retailer, sku: base.sku, url: base.url, priceCents: base.priceCents,
        unitCount: 2, availability: base.availability, context: base.context, observedAt: base.observedAt, evidence: base.evidence)
    let kit = ReviewedMatcher().compare(product: kitProduct(), scanned: first, alternative: bulk, now: checked)
    #expect(kit.unitGap == nil)
    #expect(!kit.canSave(at: checked))
}

@Test func unitObservationFreshnessOverridesItsPresentation() {
    let result = disposableUnitPair()
    #expect(result.presentation(at: checked.addingTimeInterval(900)) == .saved)
    #expect(result.presentation(at: checked.addingTimeInterval(86_400)) == .historical)
    #expect(result.presentation(at: checked.addingTimeInterval(-1)) == .unresolved)
    #expect(!result.canSave(at: checked.addingTimeInterval(900)))
}

@Test func unitObservationCannotMutateAnExistingSavingsLedger() async throws {
    let store = FakeDodgeStore()
    _ = try await store.save(syntheticComparison(), at: checked)
    let before = try await store.items()
    #expect(before.count == 1)
    let result = try await store.save(disposableUnitPair(), at: checked)
    guard case .rejected = result else { Issue.record("Unit observation created pack savings"); return }
    #expect(try await store.items() == before)
    #expect(try await store.totalPotentialSavingsCents() == 550)
}

@Test func comparisonSelectionPrefersEqualPacksThenNearestComparableCount() {
    let a = sampleOffer(price: 1199, count: 2)
    let nearest = sampleOffer(price: 1099, count: 3, audience: .men, audienceQuote: "men's", sku: "near")
    let dramatic = sampleOffer(price: 100, count: 8, audience: .men, audienceQuote: "men's", sku: "cheap-bulk")
    let equal = sampleOffer(price: 1299, count: 2, audience: .men, audienceQuote: "men's", sku: "same-pack")
    let matcher = ReviewedMatcher(), product = sampleProduct(count: 2)
    let samePack = matcher.match(product: product, offers: [dramatic, nearest, equal, a], now: checked)
    #expect(samePack.alternative?.sku == "same-pack")
    #expect(samePack.presentation(at: checked) == .cheaper)
    let closest = matcher.match(product: product, offers: [dramatic, nearest, a], now: checked)
    #expect(closest.alternative?.sku == "near")
    #expect(closest.presentation(at: checked) == .conditionalUnitGap)
}

@Test func unitSelectionPrefersComparableFitThenRationalPriceThenStableIdentity() {
    let a = sampleOffer(price: 1199, count: 2)
    let conditional = sampleOffer(price: 100, count: 1, audience: .men, audienceQuote: "men's", sku: "conditional")
    let comparable = sampleOffer(price: 1099, count: 3, audience: .men, audienceQuote: "men's", sku: "comparable")
    let matcher = DeterministicTwinMatcher(), product = sampleProduct(count: 2)
    let result = matcher.match(product: product, offers: [conditional, comparable, a],
        suitability: [sampleJudgment(a, conditional, status: .conditional), sampleJudgment(a, comparable)], now: checked)
    #expect(result.alternative?.sku == "comparable")
    let high = sampleOffer(price: 600, count: 1, audience: .men, audienceQuote: "men's", sku: "high")
    let lower = sampleOffer(price: 900, count: 3, audience: .men, audienceQuote: "men's", sku: "lower")
    let selected = ReviewedMatcher().match(product: product, offers: [high, lower, a], now: checked)
    #expect(selected.alternative?.sku == "lower")
    let tied = sampleOffer(price: 300, count: 1, audience: .men, audienceQuote: "men's", sku: "tie")
    let orderA = ReviewedMatcher().match(product: product, offers: [lower, tied, a], now: checked)
    let orderB = ReviewedMatcher().match(product: product, offers: [tied, lower, a], now: checked)
    #expect(orderA.alternative?.id == orderB.alternative?.id)
}

@Test func sameSizeConditionalFitIsPreferredAndHasNoNumericalGapFields() throws {
    let a = sampleOffer(price: 1199, count: 2)
    let same = sampleOffer(price: 1099, count: 2, audience: .men, audienceQuote: "men's", sku: "same-conditional")
    let cross = sampleOffer(price: 100, count: 3, audience: .men, audienceQuote: "men's", sku: "cross-conditional")
    let result = DeterministicTwinMatcher().match(product: sampleProduct(count: 2), offers: [cross, a, same],
        suitability: [sampleJudgment(a, same, status: .conditional), sampleJudgment(a, cross, status: .conditional)], now: checked)
    #expect(result.alternative?.sku == "same-conditional")
    #expect(result.unitGap == nil && result.gap == nil)
    #expect(result.presentation(at: checked) == .conditionalUnitPrices)
    let pair = try #require(result.unitPrices)
    let encoded = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(pair)) as? [String: Any])
    #expect(encoded["percent"] == nil && encoded["differenceCentsPerUnit"] == nil)
    #expect(!result.canSave(at: checked))
}

@Test func storedUnitNumbersMustMatchTheRevalidatedObservation() throws {
    let actual = disposableUnitPair()
    let original = try #require(actual.unitGap)
    let wrong = UnitPriceGap(scanned: original.scanned, alternative: original.alternative, percent: 999)
    let forged = Comparison(product: actual.product, scanned: actual.scanned, alternative: actual.alternative,
        verdict: actual.verdict, suitability: actual.suitability, unitGap: wrong)
    #expect(forged.presentation(at: checked) == .unresolved)
    #expect(!forged.canSave(at: checked))
}
