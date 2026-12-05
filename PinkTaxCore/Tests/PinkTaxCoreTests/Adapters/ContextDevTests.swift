import Foundation
import Testing
@testable import PinkTaxCore

struct StubReply: Sendable {
    var status = 200
    var body: String
    var headers: [String: String] = [:]
    var delay: Duration = .zero
}

actor ReplayTransport: HTTPTransport {
    private var replies: [StubReply]
    private(set) var requests: [URLRequest] = []
    private(set) var peak = 0
    private var active = 0
    init(_ replies: [StubReply]) { self.replies = replies }
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        guard !replies.isEmpty else { throw URLError(.badServerResponse) }
        let reply = replies.removeFirst()
        active += 1
        peak = max(peak, active)
        defer { active -= 1 }
        try await Task.sleep(for: reply.delay)
        return (Data(reply.body.utf8), HTTPURLResponse(url: request.url!, statusCode: reply.status,
            httpVersion: nil, headerFields: reply.headers)!)
    }
}

actor RecordedSleeps {
    private(set) var seconds: [TimeInterval] = []
    func record(_ value: TimeInterval) { seconds.append(value) }
}

let targetPage = #"""
{"product":{"success":true,"data":{"isProductPage":true,"product":{"name":"Twin Blade Women's Razor - 12ct - Dealworthy™","brand":null,"sku":null,"price":2.29,"currency":"USD","availability":"in_stock","features":["Twin blade","Pack of 12"],"targetAudience":["Women"]}}},"metadata":{"canonicalUrl":"https://www.target.com/p/razor/-/A-1003954751","headings":[{"level":1,"text":"Twin Blade Women's Razor - 12ct - Dealworthy™"}]},"markdown":{"data":"# Twin Blade Women's Razor - 12ct - Dealworthy™\nDisposable razors for whole body."},"cache_metadata":{"status":"hit","age_ms":60000}}
"""#
let walgreensPage = #"""
{"product":{"success":true,"data":{"isProductPage":true,"product":{"name":"Gillette Venus Sensitive Women's Disposable Razors 7.0 ea","brand":"Gillette Venus","sku":"400692124","price":16.99,"currency":"USD","availability":"limited_availability","features":["3-Bladed","Pivoting head"],"targetAudience":["Women"]}}},"cache_metadata":{"status":"miss","age_ms":0}}
"""#

@Test func contextDecodesSelectedProductAndRequestShape() async throws {
    let transport = ReplayTransport([StubReply(body: targetPage, headers: ["Date":"Fri, 15 Jan 2027 08:00:00 GMT"]),
                                     StubReply(body: walgreensPage)])
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let client = ContextDevClient(apiKey: "fixture-token", transport: transport, clock: { now })
    let target = try await client.scrape(url: URL(string: "https://www.target.com/p/-/A-1003954751")!)
    #expect(target.priceCents == 229)
    #expect(target.product.sku == nil)
    #expect(target.productPin == "1003954751")
    #expect(target.observedAt == HTTPDate.parse("Fri, 15 Jan 2027 08:00:00 GMT")!.addingTimeInterval(-60))
    #expect(target.h1 == "Twin Blade Women's Razor - 12ct - Dealworthy™")
    let walgreens = try await client.scrape(url: URL(string: "https://www.walgreens.com/store/c/venus/ID=300470053-product")!)
    #expect(walgreens.priceCents == 1699)
    #expect(walgreens.product.sku == "400692124")
    #expect(walgreens.observedAt == now)
    let requests = await transport.requests
    #expect(requests.count == 2)
    let body = try #require(JSONSerialization.jsonObject(with: requests[0].httpBody!) as? [String: Any])
    #expect((body["formats"] as? [String: Bool]) == ["product":true,"markdown":true])
    #expect(body["maxAgeMs"] as? Int == 900000)
    #expect(requests[0].value(forHTTPHeaderField: "Authorization") == "Bearer fixture-token")
}

@Test(arguments: ["null", "-1", "\"invalid\""])
func contextUntrustworthyAgeIsConservative(age: String) async throws {
    let json = targetPage.replacingOccurrences(of: "60000", with: age)
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let client = ContextDevClient(apiKey: "fixture-token", transport: ReplayTransport([StubReply(body: json)]), clock: { now })
    let page = try await client.scrape(url: URL(string:"https://www.target.com/p/-/A-1003954751")!)
    #expect(page.observedAt == now.addingTimeInterval(-900))
}

@Test(arguments: [
    targetPage.replacingOccurrences(of: "\"isProductPage\":true", with: "\"isProductPage\":false"),
    targetPage.replacingOccurrences(of: "\"price\":2.29", with: "\"price\":null"),
    targetPage.replacingOccurrences(of: "\"price\":2.29", with: "\"price\":0"),
    targetPage.replacingOccurrences(of: "USD", with: "EUR")
])
func contextRejectsUnusableProduct(json: String) async throws {
    let client = ContextDevClient(apiKey: "fixture-token", transport: ReplayTransport([StubReply(body: json)]))
    await #expect(throws: AdapterError.self) {
        _ = try await client.scrape(url: URL(string:"https://www.target.com/p/-/A-123")!)
    }
}

@Test func contextRejectsRedirectsMalformedJSONAndUnavailableProducts() async throws {
    let mismatch = targetPage.replacingOccurrences(of:"A-1003954751", with:"A-999")
    let transport = ReplayTransport([StubReply(body:mismatch),StubReply(body:"broken"),
        StubReply(body:targetPage.replacingOccurrences(of:"in_stock", with:"out_of_stock"))])
    let client = ContextDevClient(apiKey:"fixture-token",transport:transport)
    let url = URL(string:"https://www.target.com/p/-/A-1003954751")!
    await #expect(throws:AdapterError.invalidProduct) { _ = try await client.scrape(url:url) }
    await #expect(throws:AdapterError.invalidResponse) { _ = try await client.scrape(url:url) }
    await #expect(throws:AdapterError.unavailableProduct) { _ = try await client.scrape(url:url) }
}

@Test func apiKeyDescriptionsAreRedactedAndValuesStillLoad() {
    let keys = APIKeys(environment:["OPENAI_API_KEY":"fixture-openai","CONTEXT_DEV_API_KEY":"fixture-context"])
    #expect(keys.openAI == "fixture-openai")
    #expect(keys.contextDev == "fixture-context")
    #expect(!String(describing:keys).contains("fixture-"))
    #expect(!String(reflecting:keys).contains("fixture-"))
    let unresolved = APIKeys(environment:[:],info:["OPENAI_API_KEY":"$(OPENAI_API_KEY)"])
    #expect(unresolved.openAI.isEmpty)
}

@Test func contextRetriesRateLimitAndReleasesSlot() async throws {
    let transport = ReplayTransport([StubReply(status: 429, body: #"{"error_code":"RATE_LIMITED"}"#, headers:["Retry-After":"2"]),
                                     StubReply(body: #"{"results":[{"url":"https://www.target.com/p/-/A-12","title":"Razor","description":"12ct"}]}"#)])
    let sleeps = RecordedSleeps()
    let client = ContextDevClient(apiKey: "fixture-token", transport: transport, limiter: RequestLimiter(limit: 1),
                                  sleep: { await sleeps.record($0) })
    let results = try await client.search(query: "razor", domain: "target.com")
    #expect(results.map(\.title) == ["Razor"])
    #expect(await sleeps.seconds == [2])
    let requests = await transport.requests
    #expect(requests.count == 2)
    let body = try #require(JSONSerialization.jsonObject(with: requests[0].httpBody!) as? [String: Any])
    #expect(body["includeDomains"] as? [String] == ["target.com"])
    #expect(body["numResults"] as? Int == 5)
}

@Test func contextStopsAfterThreeRateLimitsAndDoesNotRetryOtherErrors() async throws {
    let transport = ReplayTransport(Array(repeating: StubReply(status:429, body:#"{"error_code":"RATE_LIMITED"}"#), count:3))
    let sleeps = RecordedSleeps()
    let client = ContextDevClient(apiKey:"fixture-token", transport:transport, sleep:{ await sleeps.record($0) })
    await #expect(throws: AdapterError.http(status:429, code:"RATE_LIMITED")) { _ = try await client.search(query:"razor", domain:"target.com") }
    #expect(await transport.requests.count == 3)
    #expect(await sleeps.seconds.count == 2)
    let other = ReplayTransport([StubReply(status:401, body:#"{"error_code":"UNAUTHORIZED"}"#)])
    let unauthorized = ContextDevClient(apiKey:"fixture-token", transport:other)
    await #expect(throws: AdapterError.http(status:401, code:"UNAUTHORIZED")) { _ = try await unauthorized.search(query:"razor", domain:"target.com") }
    #expect(await other.requests.count == 1)
}

@Test func contextSharesTwoRequestLimitAcrossSearchAndScrape() async throws {
    let replies = (0..<8).map { index in StubReply(body: index.isMultiple(of: 2) ? #"{"results":[]}"# : targetPage, delay:.milliseconds(15)) }
    // Both endpoints use the same limiter; a generic transport response is sufficient here.
    let transport = ReplayTransport(replies)
    let client = ContextDevClient(apiKey:"fixture-token", transport:transport, limiter:RequestLimiter(limit:2))
    await withTaskGroup(of:Void.self) { group in
        for index in 0..<8 {
            group.addTask {
                if index.isMultiple(of:2) { _ = try? await client.search(query:"razor", domain:"target.com") }
                else { _ = try? await client.scrape(url:URL(string:"https://www.target.com/p/-/A-123")!) }
            }
        }
    }
    #expect(await transport.requests.count == 8)
    #expect(await transport.peak == 2)
}

@Test func sharedContextLimitAllowsTenRequestsAndQueuesTheRest() async throws {
    let transport = ReplayTransport(Array(repeating:StubReply(body:#"{"results":[]}"#,delay:.milliseconds(20)),count:20))
    let client = ContextDevClient(apiKey:"fixture-token",transport:transport)
    try await withThrowingTaskGroup(of:Void.self) { group in
        for index in 0..<20 {
            group.addTask { _ = try await client.search(query:"razor \(index)",domain:"walgreens.com") }
        }
        try await group.waitForAll()
    }
    #expect(await transport.requests.count == 20)
    #expect(await transport.peak == 10)
}

@Test func missingKeysFailWithoutMakingARequest() async throws {
    let transport = ReplayTransport([])
    let client = ContextDevClient(apiKey:"", transport:transport)
    await #expect(throws: AdapterError.missingKey("CONTEXT_DEV_API_KEY")) { _ = try await client.search(query:"x", domain:"target.com") }
    #expect(await transport.requests.isEmpty)
}

actor PermitProbe {
    private(set) var entered: [Int] = []
    private var releaseFirst: CheckedContinuation<Void, Never>?
    func holdFirst() async {
        entered.append(1)
        await withCheckedContinuation { releaseFirst = $0 }
    }
    func enter(_ value:Int) { entered.append(value) }
    func release() { releaseFirst?.resume(); releaseFirst = nil }
}

@Test func limiterCancellationDoesNotLeakPermits() async throws {
    let limiter = RequestLimiter(limit:1)
    let probe = PermitProbe()
    let first = Task { try await limiter.run { await probe.holdFirst() } }
    while await probe.entered.isEmpty { await Task.yield() }
    let cancelled = Task { try await limiter.run { await probe.enter(2) } }
    cancelled.cancel()
    await probe.release()
    try await first.value
    do { try await cancelled.value; Issue.record("Cancelled waiter acquired a permit") } catch is CancellationError { }
    try await limiter.run { await probe.enter(3) }
    #expect(await probe.entered == [1,3])
}

@Test func rateLimitSleepDoesNotHoldTheSharedPermit() async throws {
    let limiter = RequestLimiter(limit:1)
    let probe = PermitProbe()
    let transport = ReplayTransport([StubReply(status:429,body:#"{"error_code":"RATE_LIMITED"}"#,headers:["Retry-After":"1"]),
                                     StubReply(body:#"{"results":[]}"#)])
    let client = ContextDevClient(apiKey:"fixture-token", transport:transport, limiter:limiter, sleep:{ _ in
        // This acquisition would deadlock if the HTTP attempt still held the only permit.
        try await limiter.run { await probe.enter(9) }
    })
    _ = try await client.search(query:"x", domain:"target.com")
    #expect(await probe.entered == [9])
    #expect(await transport.requests.count == 2)
}
