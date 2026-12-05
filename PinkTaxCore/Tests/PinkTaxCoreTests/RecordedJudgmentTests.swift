import Foundation
import Testing
@testable import PinkTaxCore

@Test func recordedJudgmentRequiresBothEvidenceKeysAndTheStatedUse() async throws {
    let a = sampleOffer(), b = sampleOffer(price: 1149, audience: .men, audienceQuote: "men's")
    let recorded = sampleJudgment(a, b, status: .conditional)
    let judge = RecordedSuitabilityJudge(judgments: [recorded])
    let matching = try await judge.judge(SuitabilityRequest(intendedUse: "Body shaving", scanned: a, alternative: b))
    #expect(matching == recorded)
    let wrongUse = try await judge.judge(SuitabilityRequest(intendedUse: "Existing handle refills", scanned: a, alternative: b))
    #expect(wrongUse.status == .insufficient)
    let wrongProduct = try await judge.judge(SuitabilityRequest(intendedUse: "Body shaving", scanned: a,
        alternative: sampleOffer(price: 1149, audience: .men, audienceQuote: "men's", sku: "other")))
    #expect(wrongProduct.status == .insufficient)
}

@Test func reviewedStarterKitReplayPreservesEvidenceAndNegativeControl() async throws {
    let fixture = ReviewedKitFixture.selection
    let lookup = OfferLookupUpdate(phase: .completed, selection: fixture)
    let matcher = DeterministicTwinMatcher()
    let requests = matcher.suitabilityRequests(product: ReviewedKitFixture.product, lookup: lookup, intendedUse: ReviewedKitFixture.intendedUse)
    let request = try #require(requests.first)
    let judge = RecordedSuitabilityJudge(judgments: [ReviewedKitFixture.judgment])
    let judgment = try await judge.judge(request)
    let result = matcher.match(product: ReviewedKitFixture.product, lookup: lookup, suitability: [judgment], now: ReviewedKitFixture.replayTime)
    #expect(result.verdict == .premium)
    #expect(result.gap?.packDifferenceCents == 100)
    #expect(result.gap?.quantity == 1)
    #expect(result.canSave(at: ReviewedKitFixture.replayTime))
    #expect(result.scanned?.observedAt == Date(timeIntervalSince1970: 1_796_435_832))
    #expect(result.suitability?.materialDifferences.count == 2)
    let negative = try await judge.judge(SuitabilityRequest(intendedUse: "I already own a Venus handle and need refills", scanned: try #require(fixture.scanned), alternative: try #require(fixture.alternatives.first)))
    #expect(negative.status == .insufficient)
    let unsupported = matcher.match(product: ReviewedKitFixture.product, lookup: lookup, suitability: [negative], now: ReviewedKitFixture.replayTime)
    #expect(!unsupported.canSave(at: ReviewedKitFixture.replayTime))
    #expect(!result.canSave(at: ReviewedKitFixture.replayTime.addingTimeInterval(900)))
}

@Test func unknownNamedRetailerFixturesCannotInheritABlanketApproval() async throws {
    let judge = RecordedSuitabilityJudge(judgments: [])
    for product in FixtureCatalog.products.prefix(3) {
        let offers = FixtureCatalog.offers(for: product, observedAt: checked)
        let judgment = try await judge.judge(SuitabilityRequest(intendedUse: "General shaving", scanned: offers[0], alternative: offers[1]))
        #expect(judgment.status == .insufficient)
        let result = DeterministicTwinMatcher().compare(product: product, scanned: offers[0], alternative: offers[1], suitability: judgment, now: checked)
        #expect(!result.canSave(at: checked))
    }
}
