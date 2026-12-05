import Foundation
import Testing
@testable import PinkTaxCore

func seedLine(_ page: String, url: String, date: String) throws -> Data {
    var json = try #require(JSONSerialization.jsonObject(with:Data(page.utf8)) as? [String:Any])
    json["url"] = url
    json["http_date"] = date
    return try JSONSerialization.data(withJSONObject:json)
}

@Test func highWaterAdvancesInMemoryWithoutRewritingSeedPagesEachRead() async throws {
    let file = temporaryCacheURL()
    defer { try? FileManager.default.removeItem(at:file.deletingLastPathComponent()) }
    let now = Date(timeIntervalSince1970:1_800_000_000)
    let store = OfferCacheStore(fileURL:file)
    _ = try await store.mergeSeedPages(data:seedLine(targetPage,url:"https://www.target.com/p/-/A-1003954751",date:"Fri, 15 Jan 2027 08:00:00 GMT"),now:now)
    let state = try Data(contentsOf:file)
    let pages = try Data(contentsOf:file.appendingPathExtension("pages"))
    #expect(try await store.effectiveNow(now.addingTimeInterval(1)) == now.addingTimeInterval(1))
    #expect(try Data(contentsOf:file) == state)
    #expect(try Data(contentsOf:file.appendingPathExtension("pages")) == pages)
    #expect(try await store.effectiveNow(now.addingTimeInterval(-10)) == now.addingTimeInterval(1))
    _ = try await store.effectiveNow(now.addingTimeInterval(60))
    #expect(try Data(contentsOf:file) != state)
    #expect(try Data(contentsOf:file.appendingPathExtension("pages")) == pages)
}

@Test func seedPreservesObservedAtAcrossReloadAndDoesNotOverwriteNewerPages() async throws {
    let date = "Fri, 15 Jan 2027 08:00:00 GMT"
    let now = try #require(HTTPDate.parse(date))
    let url = URL(string:"https://www.target.com/p/-/A-1003954751")!
    let file = temporaryCacheURL()
    defer { try? FileManager.default.removeItem(at:file.deletingLastPathComponent()) }
    let store = OfferCacheStore(fileURL:file)
    let seed = try seedLine(targetPage,url:url.absoluteString,date:date)
    #expect(try await store.mergeSeedPages(data:seed,now:now) == 1)
    #expect(await store.page(for:url)?.observedAt == now.addingTimeInterval(-60))
    let newer = try ContextDevClient.decodePage(data:Data(targetPage.utf8),url:url,httpDate:date,now:now.addingTimeInterval(100))
    try await store.savePage(newer)
    let olderSeed = try seedLine(targetPage,url:url.absoluteString,date:"Fri, 15 Jan 2027 07:00:00 GMT")
    _ = try await store.mergeSeedPages(data:olderSeed,now:now)
    let reloaded = OfferCacheStore(fileURL:file)
    #expect(await reloaded.page(for:url)?.observedAt == newer.observedAt)
    #expect(OfferFreshness.classify(observedAt:await reloaded.page(for:url)?.observedAt,now:now.addingTimeInterval(1000)) == .saved)
}

@Test func freshSeedAvoidsScrapesAfterLiveSearchAndOldSeedPublishesSavedThenRefresh() async throws {
    let date = "Fri, 15 Jan 2027 08:00:00 GMT"
    let now = try #require(HTTPDate.parse(date))
    let store = OfferCacheStore()
    let mens = targetPage.replacingOccurrences(of:"Women's",with:"Men's").replacingOccurrences(of:"1003954751",with:"94767331")
    let a = try seedLine(targetPage,url:"https://www.target.com/p/-/A-1003954751",date:date)
    let b = try seedLine(mens,url:"https://www.target.com/p/-/A-94767331",date:date)
    _ = try await store.mergeSeedPages(data:a + Data([10]) + b,now:now)
    let transport = ReplayTransport([StubReply(body:targetSearch),StubReply(body:menSearch)])
    let finder = ContextDevOfferFinder(client:ContextDevClient(apiKey:"fixture-token",transport:transport),cache:store,clock:{now})
    let updates = try await collect(finder,FixtureCatalog.products[1])
    #expect(updates.last?.offers.count == 2)
    #expect(updates.last?.freshness == .fresh)
    #expect(await transport.requests.count == 2)
    #expect(await transport.requests.allSatisfy { $0.url?.lastPathComponent == "search" })
    let later = now.addingTimeInterval(1000)
    let refreshTransport = ReplayTransport([StubReply(body:targetPage.replacingOccurrences(of:"60000",with:"0"),headers:["Date":"Fri, 15 Jan 2027 08:16:40 GMT"]),
        StubReply(body:mens.replacingOccurrences(of:"60000",with:"0"),headers:["Date":"Fri, 15 Jan 2027 08:16:40 GMT"])])
    let refreshFinder = ContextDevOfferFinder(client:ContextDevClient(apiKey:"fixture-token",transport:refreshTransport),cache:store,clock:{later})
    let wrapped = CachingOfferFinder(inner:refreshFinder,store:store,clock:{later})
    let refreshed = try await collect(wrapped,FixtureCatalog.products[1])
    #expect(refreshed.contains { $0.phase == .refreshing && $0.freshness == .saved && $0.offers.count == 2 })
    #expect(refreshed.last?.freshness == .fresh)
    #expect(await refreshTransport.requests.count == 2)
}

@Test func seedSkipsFailedChecksAndInvalidRowsWithoutCreatingFalseObservations() async throws {
    let now = Date(timeIntervalSince1970:1_800_000_000)
    let invalid = try seedLine(targetPage.replacingOccurrences(of:"\"success\":true",with:"\"success\":false"),
        url:"https://www.target.com/p/-/A-1003954751",date:"Fri, 15 Jan 2027 08:00:00 GMT")
    let store = OfferCacheStore()
    #expect(try await store.mergeSeedPages(data:Data("invalid\n".utf8) + invalid,now:now) == 0)
    #expect(await store.page(for:URL(string:"https://www.target.com/p/-/A-1003954751")!) == nil)
}
