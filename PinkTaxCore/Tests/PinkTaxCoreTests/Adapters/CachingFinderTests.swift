import Foundation
import Testing
@testable import PinkTaxCore

final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Date
    init(_ value: Date) { self.value = value }
    func now() -> Date { lock.withLock { value } }
    func set(_ date: Date) { lock.withLock { value = date } }
}

actor CountingFinder: OfferFinder {
    private(set) var calls = 0
    let result: [Offer]
    let failure: Bool
    let reason: String?
    let selection: OfferSelection?
    init(result: [Offer], failure: Bool = false, reason: String? = nil, selection: OfferSelection? = nil) {
        self.result = result; self.failure = failure; self.reason = reason; self.selection = selection
    }
    nonisolated func offers(for product: ProductIdentity) -> AsyncThrowingStream<OfferLookupUpdate, Error> {
        AsyncThrowingStream { continuation in
            Task {
                await self.increment()
                try await Task.sleep(for:.milliseconds(20))
                if self.failure { continuation.finish(throwing:URLError(.timedOut)); return }
                continuation.yield(OfferLookupUpdate(phase:.completed, offers:self.result, freshness:.fresh, reason:self.reason, selection:self.selection))
                continuation.finish()
            }
        }
    }
    private func increment() { calls += 1 }
}

@Test func partialRefreshKeepsDatedCounterpartWithoutResettingItsAge() async throws {
    let now = Date(timeIntervalSince1970:1_800_000_000)
    let product = FixtureCatalog.products[0]
    let old = FixtureCatalog.offers(for:product, observedAt:now.addingTimeInterval(-1000))
    let new = FixtureCatalog.offers(for:product, observedAt:now)[0]
    let store = OfferCacheStore()
    let key = OfferCacheStore.lookupKey(product)
    try await store.save(offers:old,for:key,now:now,selection:OfferSelection(scanned:old[0], alternatives:[old[1]]))
    let inner = CountingFinder(result:[new],reason:"Counterpart lookup failed", selection:OfferSelection(scanned:new,alternatives:[]))
    let updates = try await collect(CachingOfferFinder(inner:inner,store:store,clock:{now}),product)
    #expect(updates.last?.selection?.scanned?.observedAt == now)
    #expect(updates.last?.selection?.alternatives.first?.observedAt == now.addingTimeInterval(-1000))
    #expect(updates.last?.offers.count == 2)
    #expect(updates.last?.freshness == .saved)
}

func collect(_ finder: any OfferFinder, _ product: ProductIdentity = FixtureCatalog.products[0]) async throws -> [OfferLookupUpdate] {
    var updates: [OfferLookupUpdate] = []
    for try await update in finder.offers(for:product) { updates.append(update) }
    return updates
}

@Test func freshCachedOffersWorkOfflineWithoutNetworkOrSpinner() async throws {
    let now = Date(timeIntervalSince1970:1_800_000_000)
    let product = FixtureCatalog.products[0]
    let offers = FixtureCatalog.offers(for:product, observedAt:now.addingTimeInterval(-100))
    let store = OfferCacheStore()
    try await store.save(offers:offers, for:OfferCacheStore.lookupKey(product), now:now)
    let inner = CountingFinder(result:[])
    let finder = CachingOfferFinder(inner:inner, store:store, clock:{now}, isOnline:{false})
    let updates = try await collect(finder)
    #expect(updates.count == 1)
    #expect(updates.last?.phase == .completed)
    #expect(updates.last?.freshness == .fresh)
    #expect(updates.last?.reason == "Offline")
    #expect(updates.last?.offers == offers)
    #expect(await inner.calls == 0)
}

@Test func staleCachePublishesRefreshAndKeepsOldObservationOnFailure() async throws {
    let now = Date(timeIntervalSince1970:1_800_000_000)
    let product = FixtureCatalog.products[0]
    let old = FixtureCatalog.offers(for:product, observedAt:now.addingTimeInterval(-1000))
    let store = OfferCacheStore()
    let key = OfferCacheStore.lookupKey(product)
    try await store.save(offers:old, for:key, now:now)
    let failure = CountingFinder(result:[], failure:true)
    let finder = CachingOfferFinder(inner:failure, store:store, clock:{now})
    let updates = try await collect(finder)
    #expect(updates.map(\.phase) == [.refreshing,.completed])
    #expect(updates.map(\.freshness) == [.saved,.saved])
    #expect(updates.last?.offers == old)
    #expect(await store.offers(for:key) == old)
    #expect(await failure.calls == 1)
    let fresh = FixtureCatalog.offers(for:product, observedAt:now)
    let refreshed = try await collect(CachingOfferFinder(inner:CountingFinder(result:fresh), store:store, clock:{now}))
    #expect(refreshed.map(\.freshness) == [.saved,.fresh])
    #expect(refreshed.last?.offers.first?.observedAt == now)
    #expect(await store.offers(for:key) == fresh)
}

@Test func identicalLookupsCoalesceAndOnlyConfirmedEmptySearchGetsNegativeCache() async throws {
    let now = Date(timeIntervalSince1970:1_800_000_000)
    let clock = TestClock(now)
    let inner = CountingFinder(result:FixtureCatalog.offers(for:FixtureCatalog.products[0], observedAt:now))
    let finder = CachingOfferFinder(inner:inner, store:OfferCacheStore(), clock:{clock.now()})
    async let first = collect(finder)
    async let second = collect(finder)
    let (a,b) = try await (first,second)
    #expect(a.last?.offers.count == 2)
    #expect(b.last?.offers.count == 2)
    #expect(await inner.calls == 1)
    let empty = CountingFinder(result:[], reason:ContextDevOfferFinder.confirmedEmptyReason)
    let negative = CachingOfferFinder(inner:empty, store:OfferCacheStore(), clock:{clock.now()})
    _ = try await collect(negative)
    _ = try await collect(negative)
    #expect(await empty.calls == 1)
    clock.set(now.addingTimeInterval(120))
    _ = try await collect(negative)
    #expect(await empty.calls == 2)
    let unconfirmed = CountingFinder(result:[])
    let uncached = CachingOfferFinder(inner:unconfirmed, store:OfferCacheStore(), clock:{now})
    _ = try await collect(uncached)
    _ = try await collect(uncached)
    #expect(await unconfirmed.calls == 2)
}

@Test func historicalAndRollbackCacheNeverBecomeFreshAndFailuresAreNotCached() async throws {
    let now = Date(timeIntervalSince1970:1_800_000_000)
    let clock = TestClock(now)
    let product = FixtureCatalog.products[0]
    let store = OfferCacheStore()
    try await store.save(offers:FixtureCatalog.offers(for:product, observedAt:now), for:OfferCacheStore.lookupKey(product), now:now)
    clock.set(now.addingTimeInterval(86_400))
    _ = try await store.effectiveNow(clock.now())
    clock.set(now.addingTimeInterval(1))
    let offline = CachingOfferFinder(inner:CountingFinder(result:[]), store:store, clock:{clock.now()}, isOnline:{false})
    let updates = try await collect(offline)
    #expect(updates.last?.freshness == .historical)
    let failure = CountingFinder(result:[], failure:true)
    let failed = CachingOfferFinder(inner:failure, store:OfferCacheStore(), clock:{now})
    for _ in 0..<2 { await #expect(throws:URLError.self) { _ = try await collect(failed) } }
    #expect(await failure.calls == 2)
}
