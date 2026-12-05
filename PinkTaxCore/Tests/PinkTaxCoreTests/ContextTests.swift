import Foundation
import Testing
@testable import PinkTaxCore

@Test func inferredRetailSellerNeedsPositivePickupEvidence() {
    let pickup = OfferContext(seller: "Fixture shop", store: "Christiana", fulfilment: "pickup", terms: "single pack",
        sellerBasis: .inferred, sellerEvidence: Evidence(quote: "Pickup at Christiana, ready in two hours", source: "https://example.com/product/W"))
    let counterpartPickup = OfferContext(seller: "Fixture shop", store: "Christiana", fulfilment: "pickup", terms: "single pack",
        sellerBasis: .inferred, sellerEvidence: Evidence(quote: "Pickup at Christiana, ready in two hours", source: "https://example.com/product/M"))
    let a = sampleOffer(context: pickup), b = sampleOffer(price: 1149, audience: .men, audienceQuote: "men's", context: counterpartPickup)
    #expect(ReviewedMatcher().compare(product: sampleProduct(), scanned: a, alternative: b, now: checked).verdict == .premium)
    let unsupported = OfferContext(seller: "Fixture shop", fulfilment: "online shipping", terms: "single pack", sellerBasis: .inferred)
    let bad = ReviewedMatcher().compare(product: sampleProduct(), scanned: sampleOffer(context: unsupported),
        alternative: sampleOffer(price: 1149, audience: .men, audienceQuote: "men's", context: unsupported), now: checked)
    guard case .cannotCompare = bad.verdict else { Issue.record("Absence of a seller line is not evidence"); return }
}

@Test func differentStoresKeepAnInformationalGapAndNeverSave() async throws {
    let aContext = OfferContext(seller: "Fixture shop", store: "Christiana", fulfilment: "pickup", terms: "single pack")
    let bContext = OfferContext(seller: "Fixture shop", store: "Jersey City", fulfilment: "pickup", terms: "single pack")
    let result = ReviewedMatcher().compare(product: sampleProduct(), scanned: sampleOffer(context: aContext),
        alternative: sampleOffer(price: 1149, audience: .men, audienceQuote: "men's", context: bContext), now: checked)
    #expect(result.verdict == .premium)
    #expect(result.gap?.packDifferenceCents == 550)
    #expect(result.differentStores)
    #expect(result.contextWarning?.contains("Christiana") == true)
    #expect(result.contextWarning?.contains("Jersey City") == true)
    #expect(!result.canSave(at: checked))
    let store = FakeDodgeStore()
    let saved = try await store.save(result, at: checked)
    guard case .rejected = saved else { Issue.record("Cross-store observation created savings"); return }
    #expect(try await store.items().isEmpty)
}

@Test func selectedListingCanSupplyAudienceButExplicitLabelConflictFails() {
    let unknown = ProductIdentity(brand: "FixtureCo", name: "Scanned pack", variant: "Sensitive", unitCount: 7,
        unitName: "razor", marketedTo: .unknown)
    let a = sampleOffer(), b = sampleOffer(price: 1149, audience: .men, audienceQuote: "men's")
    let approved = ReviewedMatcher().compare(product: unknown, scanned: a, alternative: b, now: checked)
    #expect(approved.verdict == .premium)
    let conflict = ProductIdentity(brand: "FixtureCo", name: "Scanned pack", variant: "Sensitive", unitCount: 7,
        unitName: "razor", marketedTo: .men, audienceEvidence: Evidence(quote: "men's", source: "photo label"))
    let rejected = ReviewedMatcher().compare(product: conflict, scanned: a, alternative: b, now: checked)
    guard case .cannotCompare = rejected.verdict else { Issue.record("Explicit audience conflict ignored"); return }
}

@Test func pinnedRoleStillRejectsAConflictingPackCount() {
    let fivePack = sampleProduct(count: 5)
    let a = sampleOffer(count: 12), b = sampleOffer(price: 1149, count: 12, audience: .men, audienceQuote: "men's")
    let lookup = OfferLookupUpdate(phase: .completed, selection: OfferSelection(scanned: a, alternatives: [b]))
    let result = DeterministicTwinMatcher().match(product: fivePack, lookup: lookup, suitability: [sampleJudgment(a, b)], now: checked)
    guard case .cannotCompare = result.verdict else { Issue.record("Pinned role hid a count conflict"); return }
    #expect(result.gap == nil)
}

@Test func lookupOverloadUsesInjectedMatcher() {
    let a = sampleOffer(), b = sampleOffer(price: 1149, audience: .men, audienceQuote: "men's")
    let lookup = OfferLookupUpdate(phase: .completed, selection: OfferSelection(scanned: a, alternatives: [b]))
    let matcher: any TwinMatcher = FakeTwinMatcher(verdict: .equal)
    let comparison = matcher.match(product: sampleProduct(), lookup: lookup, suitability: [sampleJudgment(a, b)], now: checked)
    #expect(comparison.verdict == .equal)
}

@Test func presentationOwnsPremiumEvidenceContextAndFreshness() {
    let premium = syntheticComparison()
    #expect(premium.presentation(at: checked) == .verifiedPremium)
    #expect(premium.presentation(at: checked.addingTimeInterval(900)) == .saved)
    #expect(premium.presentation(at: checked.addingTimeInterval(86_400)) == .historical)
    let aContext = OfferContext(seller: "Fixture shop", store: "Christiana", fulfilment: "pickup", terms: "single pack")
    let bContext = OfferContext(seller: "Fixture shop", store: "Jersey City", fulfilment: "pickup", terms: "single pack")
    let crossed = ReviewedMatcher().compare(product: sampleProduct(), scanned: sampleOffer(context: aContext),
        alternative: sampleOffer(price: 1149, audience: .men, audienceQuote: "men's", context: bContext), now: checked)
    #expect(crossed.presentation(at: checked) == .conditionalGap)
    #expect(!crossed.canSave(at: checked))
    let forged = Comparison(product: sampleProduct(), scanned: sampleOffer(price: 100),
        alternative: sampleOffer(price: 200, audience: .men, audienceQuote: "men's"), verdict: .premium)
    #expect(forged.presentation(at: checked) == .unresolved)
}

@Test func unresolvedSellerCannotUseItsNonemptyName() {
    let context = OfferContext(seller: "Named but unverified", store: "Christiana", fulfilment: "pickup", terms: "single pack", sellerBasis: .unresolved)
    let result = ReviewedMatcher().compare(product: sampleProduct(), scanned: sampleOffer(context: context),
        alternative: sampleOffer(price: 1149, audience: .men, audienceQuote: "men's", context: context), now: checked)
    guard case .cannotCompare = result.verdict else { Issue.record("Unresolved seller became a verified offer"); return }
    #expect(result.presentation(at: checked) == .unresolved)
    #expect(!result.canSave(at: checked))
}

@Test(arguments: [(nil, nil), ("", ""), ("Christiana", nil), ("Christiana", "")] as [(String?, String?)])
func unknownPickupStoreIsConditionalAndCannotSave(stores: (String?, String?)) {
    let a = OfferContext(seller: "Fixture shop", store: stores.0, fulfilment: "pickup", terms: "single pack")
    let b = OfferContext(seller: "Fixture shop", store: stores.1, fulfilment: "pickup", terms: "single pack")
    let result = ReviewedMatcher().compare(product: sampleProduct(), scanned: sampleOffer(context: a),
        alternative: sampleOffer(price: 1149, audience: .men, audienceQuote: "men's", context: b), now: checked)
    #expect(result.gap?.packDifferenceCents == 550)
    #expect(result.differentStores)
    #expect(result.presentation(at: checked) == .conditionalGap)
    #expect(!result.canSave(at: checked))
}

@Test func shippingSavingNeedsIndependentlyMatchedMarket() {
    for (first, second) in [(nil, nil), ("SF", "NY"), ("", "")] as [(String?, String?)] {
        let a = OfferContext(seller: "Fixture shop", fulfilment: "online shipping", terms: "single pack", market: first)
        let b = OfferContext(seller: "Fixture shop", fulfilment: "online shipping", terms: "single pack", market: second)
        let result = ReviewedMatcher().compare(product: sampleProduct(), scanned: sampleOffer(context: a),
            alternative: sampleOffer(price: 1149, audience: .men, audienceQuote: "men's", context: b), now: checked)
        #expect(result.gap?.packDifferenceCents == 550)
        #expect(result.presentation(at: checked) == .conditionalGap)
        #expect(!result.canSave(at: checked))
    }
    #expect(syntheticComparison().presentation(at: checked) == .verifiedPremium)
}

@Test func unreadableCountOffersCloseUpOrPackChoice() {
    let product = ProductIdentity(brand: "FixtureCo", name: "Sensitive razor", variant: "Sensitive", unitCount: nil,
        unitName: "razor", marketedTo: .unknown)
    let a = sampleOffer(), b = sampleOffer(price: 1149, audience: .men, audienceQuote: "men's")
    let result = ReviewedMatcher().compare(product: product, scanned: a, alternative: b, now: checked)
    guard case .cannotCompare(let reason) = result.verdict else { Issue.record("Unreadable count became a verified pack"); return }
    #expect(reason.contains("close-up") && reason.contains("choose"))
    #expect(!result.canSave(at: checked))
}

@Test(arguments: [Optional<Date>.none, Optional(checked.addingTimeInterval(1))])
func unknownOrFutureObservationNeverPresentsAVerifiedPremium(observedAt: Date?) {
    let a = sampleOffer(observedAt: observedAt)
    let b = sampleOffer(price: 1149, audience: .men, audienceQuote: "men's")
    let result = ReviewedMatcher().compare(product: sampleProduct(), scanned: a, alternative: b, now: checked)
    #expect(result.verdict == .premium)
    #expect(result.presentation(at: checked) == .unresolved)
    #expect(!result.canSave(at: checked))
}
