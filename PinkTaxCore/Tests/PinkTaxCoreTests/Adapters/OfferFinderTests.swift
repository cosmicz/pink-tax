import Foundation
import Testing
@testable import PinkTaxCore

let targetSearch = #"{"results":[{"url":"https://www.target.com/c/category","title":"Women's Razors","description":"12ct"},{"url":"https://www.target.com/p/-/A-1003954751","title":"Twin Blade Women's Razor - 12ct - Dealworthy","description":"12ct"}]}"#
let menSearch = #"{"results":[{"url":"https://evil.test/p/-/A-88","title":"Twin Blade Men's Razor 12ct Dealworthy"},{"url":"https://www.target.com/p/-/A-94767331","title":"Twin Blade Men's Razor - 12ct - Dealworthy"}]}"#

@Test func offerFinderScrapesBothAudiencesAndUsesPageEvidence() async throws {
    let now = Date(timeIntervalSince1970:1_800_000_000)
    let mensPage = targetPage.replacingOccurrences(of:"Women's", with:"Men's").replacingOccurrences(of:"1003954751", with:"94767331")
    let transport = ReplayTransport([StubReply(body:targetSearch),StubReply(body:targetPage),StubReply(body:menSearch),StubReply(body:mensPage)])
    let client = ContextDevClient(apiKey:"fixture-token", transport:transport, clock:{now})
    let finder = ContextDevOfferFinder(client:client, cache:OfferCacheStore(), clock:{now})
    let updates = try await collect(finder, FixtureCatalog.products[1])
    #expect(updates.map(\.phase) == [.pending,.completed])
    let offers = try #require(updates.last?.offers)
    #expect(offers.count == 2)
    #expect(updates.last?.selection?.scanned?.priceCents == 229)
    #expect(updates.last?.selection?.alternatives.count == 1)
    #expect(offers.map(\.priceCents) == [229,229])
    #expect(offers.map(\.unitCount) == [12,12])
    #expect(offers.map { $0.evidence.marketedTo } == [.women,.men])
    #expect(offers.allSatisfy { $0.evidence.quantityVerified })
    #expect(offers.first?.evidence.selectedVariant == FixtureCatalog.products[1].variant)
    #expect(offers.first?.evidence.variantVerified == true)
    #expect(offers.first?.context.seller.isEmpty == true)
    #expect(offers.first?.observedAt == now.addingTimeInterval(-60))
    #expect(await transport.requests.count == 4)
}

@Test func termsStripMarkdownAndExcludeSitewideBanner() throws {
    let markdown = "- [**20% OFF eligible items sitewide with code CYBER20**](https://example.test/promotion)\n# Twin Blade Women's Razor 12ct\nPickup at Christiana\nShip to 19702"
    var json = try #require(JSONSerialization.jsonObject(with:Data(targetPage.utf8)) as? [String:Any])
    json["markdown"] = ["data":markdown]
    let page = try ContextDevClient.decodePage(data:JSONSerialization.data(withJSONObject:json),url:URL(string:"https://www.target.com/p/-/A-1003954751")!,httpDate:nil,now:Date())
    let offer = ContextOfferEvidence.offer(page:page,retailer:.target,scanned:nil)
    #expect(!offer.context.terms.contains("CYBER20"))
    #expect(!offer.context.terms.contains("https:"))
    #expect(offer.context.terms.lowercased().contains("before promotions"))
    #expect(TextEvidence.plainText("- [**Buy 1, Get 1 50% OFF**](https://example.test/promotion)") == "Buy 1, Get 1 50% OFF")
}

@Test func walgreensContextUsesRenderedPickupAndKeepsPromotionsAsEvidence() throws {
    let json = walgreensPage.dropLast() + ##", "markdown":{"data":"# Gillette Venus Sensitive Women's Disposable Razors 7.0 ea\n**In stock at** 20321 Susan Leslie Dr, Ashburn, VA\n20% OFF eligible items with code CYBER20\nPickup available"}}"##
    let page = try ContextDevClient.decodePage(data:Data(json.utf8),url:URL(string:"https://www.walgreens.com/store/c/venus/ID=300470053-product")!,httpDate:nil,now:Date())
    let offer = ContextOfferEvidence.offer(page:page,retailer:.walgreens,scanned:nil)
    #expect(offer.context.seller == "Walgreens")
    #expect(offer.context.sellerBasis == .inferred)
    #expect(offer.context.store == "20321 Susan Leslie Dr, Ashburn, VA")
    #expect(offer.context.fulfilment == "pickup")
    #expect(offer.context.sellerEvidence?.quote == "**In stock at** 20321 Susan Leslie Dr, Ashburn, VA")
    #expect(!offer.context.terms.isEmpty)
    let unavailablePage = try ContextDevClient.decodePage(data:Data(json.replacingOccurrences(of:"In stock at",with:"Out of stock at").utf8),url:page.url,httpDate:nil,now:Date())
    let unavailable = ContextOfferEvidence.offer(page:unavailablePage,retailer:.walgreens,scanned:nil)
    #expect(unavailable.priceCents == 1699)
    #expect(unavailable.availability == .outOfStock)
    #expect(unavailable.context.store == "20321 Susan Leslie Dr, Ashburn, VA")
}

@Test func unknownPhotoAudienceAndSpacedBrandCanBindConfirmedPage() async throws {
    let now = Date(timeIntervalSince1970:1_800_000_000)
    let product = ProductIdentity(brand:"deal worthy",name:"Twin Blade Razor",variant:"Twin Blade 12ct",unitCount:12,unitName:"razor",marketedTo:.unknown)
    let page = try ContextDevClient.decodePage(data:Data(targetPage.utf8),url:URL(string:"https://www.target.com/p/-/A-1003954751")!,httpDate:nil,now:now)
    let offer = ContextOfferEvidence.offer(page:page,retailer:.target,scanned:product)
    #expect(offer.evidence.variantVerified)
    #expect(offer.evidence.marketedTo == .women)
    #expect(offer.evidence.audienceEvidence?.quote == "Women's")
    let contextPage = try ContextDevClient.decodePage(data:Data(targetPage.replacingOccurrences(of:"Disposable razors for whole body.",with:"Disposable razors for whole body.\\nPickup at Christiana\\nShip to 19702").utf8),url:page.url,httpDate:nil,now:now)
    let pickup = ContextOfferEvidence.offer(page:contextPage,retailer:.target,scanned:product)
    #expect(pickup.context.seller == "Target")
    #expect(pickup.context.sellerBasis == .inferred)
    #expect(pickup.context.sellerEvidence?.quote == "Pickup at Christiana")
    #expect(pickup.context.sellerEvidence?.source == pickup.evidence.source)
    #expect(pickup.context.market == "Ship to 19702")
    let mens = targetPage.replacingOccurrences(of:"Women's",with:"Men's").replacingOccurrences(of:"1003954751",with:"94767331")
    let transport = ReplayTransport([StubReply(body:targetSearch),StubReply(body:targetPage),StubReply(body:menSearch),StubReply(body:mens)])
    let finder = ContextDevOfferFinder(client:ContextDevClient(apiKey:"fixture-token",transport:transport,clock:{now}),clock:{now})
    let updates = try await collect(finder,product)
    #expect(updates.last?.selection?.scanned?.evidence.marketedTo == .women)
    #expect(updates.last?.selection?.alternatives.first?.evidence.marketedTo == .men)
}

@Test func finderDoesNotUseSearchSnippetsForCountOrInventAlternative() async throws {
    let noCount = targetPage.replacingOccurrences(of:"12ct", with:"package")
    let transport = ReplayTransport([StubReply(body:targetSearch),StubReply(body:noCount),StubReply(body:#"{"results":[]}"#)])
    let finder = ContextDevOfferFinder(client:ContextDevClient(apiKey:"fixture-token", transport:transport))
    let updates = try await collect(finder,FixtureCatalog.products[1])
    #expect(updates.last?.offers.isEmpty == true)
    #expect(updates.last?.selection?.scanned == nil)
    #expect(updates.last?.reason?.contains("exact scanned variant") == true)
    #expect(updates.last?.reason != ContextDevOfferFinder.confirmedEmptyReason)
}

@Test func finderPinsValidatedPagesAndInvalidatesChangedVariant() async throws {
    let now = Date(timeIntervalSince1970:1_800_000_000)
    let product = FixtureCatalog.products[1]
    let store = OfferCacheStore()
    let key = OfferCacheStore.lookupKey(product,namespace:"target.com") + "|scanned"
    try await store.setPin(ProductURLPin(url:URL(string:"https://www.target.com/p/-/A-123")!,sku:"A-123",variant:product.variant,savedAt:now), for:key)
    let wrong = targetPage.replacingOccurrences(of:"12ct", with:"5ct")
    let transport = ReplayTransport([StubReply(body:wrong),StubReply(body:targetSearch),StubReply(body:targetPage),StubReply(body:#"{"results":[]}"#)])
    let finder = ContextDevOfferFinder(client:ContextDevClient(apiKey:"fixture-token", transport:transport, clock:{now}),cache:store, clock:{now})
    let updates = try await collect(finder,product)
    #expect(updates.last?.offers.first?.unitCount == 12)
    #expect(try await store.pin(for:key, now:now)?.url.absoluteString.contains("1003954751") == true)
    #expect(await transport.requests.count == 4)
}

@Test func finderChecksLaterCandidatesForExactVariant() async throws {
    let now = Date(timeIntervalSince1970:1_800_000_000)
    let search = #"{"results":[{"url":"https://www.target.com/p/-/A-5","title":"Twin Blade Women's Razor 5ct Dealworthy"},{"url":"https://www.target.com/p/-/A-1003954751","title":"Twin Blade Women's Razor 12ct Dealworthy"}]}"#
    let wrong = targetPage.replacingOccurrences(of:"12ct",with:"5ct").replacingOccurrences(of:"1003954751",with:"5")
    let transport = ReplayTransport([StubReply(body:search),StubReply(body:wrong),StubReply(body:targetPage),StubReply(body:#"{"results":[]}"#)])
    let finder = ContextDevOfferFinder(client:ContextDevClient(apiKey:"fixture-token",transport:transport,clock:{now}),clock:{now})
    let result = try await collect(finder,FixtureCatalog.products[1])
    #expect(result.last?.selection?.scanned?.unitCount == 12)
    #expect(result.last?.selection?.scanned?.evidence.variantVerified == true)
    #expect(await transport.requests.count == 4)
}

@Test func onlyConfirmedEmptyOwnSearchGetsNegativeMarker() async throws {
    let empty = ContextDevOfferFinder(client:ContextDevClient(apiKey:"fixture-token", transport:ReplayTransport([StubReply(body:#"{"results":[]}"#)])))
    let updates = try await collect(empty,FixtureCatalog.products[1])
    #expect(updates.last?.offers.isEmpty == true)
    #expect(updates.last?.reason == ContextDevOfferFinder.confirmedEmptyReason)
    let filtered = ContextDevOfferFinder(client:ContextDevClient(apiKey:"fixture-token", transport:ReplayTransport([StubReply(body:#"{"results":[{"url":"https://www.target.com/c/category","title":"Category"}]}"#)])))
    let other = try await collect(filtered,FixtureCatalog.products[1])
    #expect(other.last?.reason != ContextDevOfferFinder.confirmedEmptyReason)
}
