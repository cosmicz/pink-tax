import Foundation
import Testing
@testable import PinkTaxCore

@Test func cacheFreshnessBoundariesAndFutureObservation() {
    let now = Date(timeIntervalSince1970:1_800_000_000)
    #expect(OfferFreshness.classify(observedAt:now.addingTimeInterval(-899), now:now) == .fresh)
    #expect(OfferFreshness.classify(observedAt:now.addingTimeInterval(-900), now:now) == .saved)
    #expect(OfferFreshness.classify(observedAt:now.addingTimeInterval(-86399), now:now) == .saved)
    #expect(OfferFreshness.classify(observedAt:now.addingTimeInterval(-86400), now:now) == .historical)
    #expect(OfferFreshness.classify(observedAt:now.addingTimeInterval(1), now:now) == .historical)
    #expect(OfferFreshness.classify(observedAt:nil, now:now) == .unknown)
}

@Test func lookupCacheKeyScopesRetailerAndIgnoresNominatedQueries() {
    let a = ProductIdentity(brand:"deal worthy",name:"Twin Blade Razor",variant:"12ct",unitCount:12,unitName:"razor",searchQuery:"query one")
    let b = ProductIdentity(brand:"Dealworthy",name:"Twin Blade Razor",variant:"12ct",unitCount:12,unitName:"razor",searchQuery:"different query",counterpartQuery:"a different nomination")
    #expect(OfferCacheStore.lookupKey(a,namespace:"target.com") == OfferCacheStore.lookupKey(b,namespace:"target.com"))
    #expect(OfferCacheStore.lookupKey(a,namespace:"target.com") != OfferCacheStore.lookupKey(a,namespace:"walgreens.com"))
}

func temporaryCacheURL() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("offers.json") }

@Test func cachePersistsObservationsAndPreventsOlderOverwriteAndRollback() async throws {
    let url = temporaryCacheURL()
    defer { try? FileManager.default.removeItem(at:url.deletingLastPathComponent()) }
    let now = Date(timeIntervalSince1970:1_800_000_000)
    let store = OfferCacheStore(fileURL:url)
    let offers = FixtureCatalog.offers(for:FixtureCatalog.products[0], observedAt:now)
    try await store.save(offers:offers, for:"venus", now:now, selection:OfferSelection(scanned:offers[0], alternatives:[offers[1]]))
    let old = FixtureCatalog.offers(for:FixtureCatalog.products[0], observedAt:now.addingTimeInterval(-3600))
    try await store.save(offers:old, for:"venus", now:now.addingTimeInterval(1000))
    #expect(await store.offers(for:"venus") == offers)
    let reloaded = OfferCacheStore(fileURL:url)
    #expect(await reloaded.offers(for:"venus") == offers)
    #expect(await reloaded.selection(for:"venus")?.scanned == offers[0])
    #expect(await reloaded.selection(for:"venus")?.alternatives == [offers[1]])
    #expect(try await reloaded.effectiveNow(now.addingTimeInterval(-100)) == now.addingTimeInterval(1000))
    #expect(await reloaded.offers(for:"venus")?.first?.observedAt == now)
}

@Test func cacheUsesOlderPairTimeAndNegativeAndPinExpiry() async throws {
    let now = Date(timeIntervalSince1970:1_800_000_000)
    let store = OfferCacheStore()
    #expect(try await store.isConfirmedEmpty("none", now:now) == false)
    try await store.confirmEmpty("none", now:now)
    #expect(try await store.isConfirmedEmpty("none", now:now.addingTimeInterval(119)))
    #expect(try await store.isConfirmedEmpty("none", now:now.addingTimeInterval(120)) == false)
    let url = URL(string:"https://www.target.com/p/-/A-123?preselect=456")!
    try await store.setPin(ProductURLPin(url:url, sku:"456", variant:"12ct", savedAt:now), for:"razor")
    #expect(try await store.pin(for:"razor", now:now.addingTimeInterval(604799))?.url == url)
    #expect(try await store.pin(for:"razor", now:now.addingTimeInterval(604800)) == nil)
    try await store.setPin(ProductURLPin(url:url, sku:"456", variant:"12ct", savedAt:now), for:"razor")
    try await store.invalidatePin(for:"razor")
    #expect(try await store.pin(for:"razor", now:now) == nil)
    let a = FixtureCatalog.offers(for:FixtureCatalog.products[0], observedAt:now)[0]
    let b = FixtureCatalog.offers(for:FixtureCatalog.products[0], observedAt:now.addingTimeInterval(-1000))[1]
    #expect(OfferFreshness.classify(offers:[a,b], now:now) == .saved)
}

@Test func cacheToleratesCorruptFilesButDoesNotCacheInvalidOffers() async throws {
    let url = temporaryCacheURL()
    defer { try? FileManager.default.removeItem(at:url.deletingLastPathComponent()) }
    try FileManager.default.createDirectory(at:url.deletingLastPathComponent(), withIntermediateDirectories:true)
    try Data("broken".utf8).write(to:url)
    let store = OfferCacheStore(fileURL:url)
    #expect(await store.offers(for:"x") == nil)
    try await store.save(offers:[], for:"x", now:Date())
    #expect(await store.offers(for:"x") == nil)
}
