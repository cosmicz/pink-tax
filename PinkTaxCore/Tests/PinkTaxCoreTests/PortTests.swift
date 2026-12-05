import Foundation
import Testing
@testable import PinkTaxCore

@Test func identifierReturnsEveryFixtureBox() async throws {
    let products = try await FakeProductIdentifier().identify(imageData: Data([1]))
    #expect(products.count == 4)
    #expect(products.allSatisfy { $0.box?.isValid == true })
    #expect(products.first?.brand == "Gillette")
}

@Test func finderPublishesTerminalOffersAndOriginalObservation() async throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let finder = FakeOfferFinder(observedAt: now)
    var updates: [OfferLookupUpdate] = []
    for try await update in finder.offers(for: FixtureCatalog.products[0]) { updates.append(update) }
    #expect(updates.map(\.phase) == [.pending, .completed])
    #expect(updates.last?.offers.map(\.priceCents) == [1699, 1149])
    #expect(updates.last?.offers.first?.observedAt == now)
    #expect(updates.last?.isTerminal == true)
}

@Test func evidenceSurvivesSerialization() throws {
    let offer = FixtureCatalog.offers(for: FixtureCatalog.products[0], observedAt: Date())[0]
    let copy = try JSONDecoder().decode(Offer.self, from: JSONEncoder().encode(offer))
    #expect(copy == offer)
    #expect(copy.evidence.audienceEvidence?.quote.contains("women") == true)
    #expect(copy.evidence.selectedVariant == "Sensitive 7ct")
    #expect(copy.context.fulfilment == "online shipping")
}

@Test func syntheticFixtureRehearsesTheWholeJourneyThroughPorts() async throws {
    let now = Date()
    let identifier: any ProductIdentifier = FakeProductIdentifier(products: [SyntheticFixture.product])
    let finder: any OfferFinder = FakeOfferFinder(offersByProductID: [SyntheticFixture.product.id: SyntheticFixture.offers(observedAt: now)])
    let judge: any SuitabilityJudge = FakeSuitabilityJudge(status: .comparable)
    let matcher: any TwinMatcher = FakeTwinMatcher()
    let store: any DodgeStore = FakeDodgeStore()
    let product = try #require(await identifier.identify(imageData: Data()).first)
    var offers: [Offer] = []
    for try await update in finder.offers(for: product) { if update.isTerminal { offers = update.offers } }
    let requests = matcher.suitabilityRequests(product: product, offers: offers, intendedUse: "Body shaving")
    #expect(requests.count == 1)
    let request = try #require(requests.first)
    let judgment = try await judge.judge(request)
    let comparison = matcher.match(product: product, offers: offers, suitability: [judgment], now: now)
    #expect(comparison.verdict == .premium)
    let result = try await store.save(comparison, at: now)
    guard case .saved = result else { Issue.record("Rehearsal must save"); return }
    #expect(try await store.totalPotentialSavingsCents() == 550)
    #expect(try await store.items().first?.comparison.product.name.contains("Synthetic") == true)
}
