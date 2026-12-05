import Foundation
import Testing
@testable import PinkTaxCore

@Test func venusFindsSeededSensor3BeforeCounterpartWebSearch() async throws {
    let date = "Fri, 15 Jan 2027 08:00:00 GMT"
    let now = try #require(HTTPDate.parse(date))
    let womenURL = "https://www.walgreens.com/store/c/venus/ID=300470053-product"
    let menURL = "https://www.walgreens.com/store/c/sensor3/ID=300410859-product"
    let men = walgreensPage.replacingOccurrences(of:"Gillette Venus",with:"Gillette Sensor3")
        .replacingOccurrences(of:"Women's",with:"Men's").replacingOccurrences(of:"400692124",with:"400632038")
    let store = OfferCacheStore()
    _ = try await store.mergeSeedPages(data:seedLine(walgreensPage,url:womenURL,date:date)+Data([10])+seedLine(men,url:menURL,date:date),now:now)
    let originalSearch = #"{"results":[{"url":"https://www.walgreens.com/store/c/venus/ID=300470053-product","title":"Gillette Venus Sensitive Women's Disposable Razors 7.0 ea"}]}"#
    let transport = ReplayTransport([StubReply(body:walgreensPage,headers:["Date":date]),StubReply(body:men,headers:["Date":date])])
    let finder = ContextDevOfferFinder(client:ContextDevClient(apiKey:"fixture-token",transport:transport,clock:{now}),retailer:.walgreens,cache:store,clock:{now})
    let product = ProductIdentity(brand:"Gillette Venus",name:"Sensitive Disposable Razors",variant:"Sensitive 7ct",unitCount:7,unitName:"razor",marketedTo:.unknown)
    let updates = try await collect(finder,product)
    #expect(updates.last?.selection?.scanned?.priceCents == 1699)
    #expect(updates.last?.selection?.alternatives.first?.sku == "400632038")
    #expect(updates.last?.selection?.alternatives.first?.evidence.marketedTo == .men)
    #expect(updates.last?.offers.count == 2)
    let requests = await transport.requests
    #expect(requests.map { $0.url?.lastPathComponent } == ["scrape","scrape"])
    let body = try #require(JSONSerialization.jsonObject(with:requests[1].httpBody!) as? [String:Any])
    #expect(body["url"] as? String == menURL)
}
