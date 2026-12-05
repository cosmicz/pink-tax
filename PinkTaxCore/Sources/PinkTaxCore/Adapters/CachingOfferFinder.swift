import Foundation

public struct CachingOfferFinder: OfferFinder {
    private let engine: CachedLookupEngine
    public init(inner: any OfferFinder, store: OfferCacheStore,
                clock: @escaping @Sendable () -> Date = { Date() },
                isOnline: @escaping @Sendable () -> Bool = { true }) {
        engine = CachedLookupEngine(inner:inner, store:store, clock:clock, isOnline:isOnline)
    }
    public func offers(for product: ProductIdentity) -> AsyncThrowingStream<OfferLookupUpdate, Error> {
        AsyncThrowingStream { continuation in
            let task = Task { await engine.deliver(product, to:continuation) }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

private actor CachedLookupEngine {
    typealias Continuation = AsyncThrowingStream<OfferLookupUpdate, Error>.Continuation
    private let inner: any OfferFinder
    private let store: OfferCacheStore
    private let clock: @Sendable () -> Date
    private let isOnline: @Sendable () -> Bool
    private var inFlight: [String: Task<OfferLookupUpdate, Error>] = [:]
    private var subscribers: [String: [UUID: Continuation]] = [:]

    init(inner: any OfferFinder, store: OfferCacheStore, clock: @escaping @Sendable () -> Date,
         isOnline: @escaping @Sendable () -> Bool) {
        self.inner = inner; self.store = store; self.clock = clock; self.isOnline = isOnline
    }

    func deliver(_ product: ProductIdentity, to continuation: Continuation) async {
        let namespace = (inner as? any ScopedOfferFinder)?.cacheNamespace(for:product) ?? "unspecified"
        let key = OfferCacheStore.lookupKey(product,namespace:namespace)
        let cached = await store.offers(for:key)
        let cachedSelection = await store.selection(for:key)
        let cachedProduct = await store.resolvedProduct(for:key,original:product)
        let freshness = await freshness(of:cached ?? [])
        let online = isOnline()
        if let cached, freshness == .fresh || !online {
            continuation.yield(OfferLookupUpdate(phase:.completed, offers:cached, freshness:freshness, reason:online ? nil : "Offline", selection:cachedSelection,resolvedProduct:cachedProduct))
            continuation.finish()
            return
        }
        guard online else {
            continuation.yield(OfferLookupUpdate(phase:.completed, reason:"Offline; no saved retailer observation"))
            continuation.finish()
            return
        }
        if cached == nil, (try? await store.isConfirmedEmpty(key, now:clock())) == true {
            continuation.yield(OfferLookupUpdate(phase:.completed, reason:ContextDevOfferFinder.confirmedEmptyReason))
            continuation.finish()
            return
        }
        continuation.yield(OfferLookupUpdate(phase:cached == nil ? .pending : .refreshing,
            offers:cached ?? [], freshness:freshness, selection:cachedSelection,resolvedProduct:cachedProduct))
        let subscriptionID = UUID()
        subscribers[key, default:[:]][subscriptionID] = continuation
        defer {
            subscribers[key]?[subscriptionID] = nil
            if subscribers[key]?.isEmpty == true { subscribers[key] = nil }
        }
        do {
            let result = try await refresh(product, key:key)
            try Task.checkCancellation()
            if result.offers.isEmpty, let cached {
                // A disappeared page or empty refresh does not erase dated observations.
                continuation.yield(OfferLookupUpdate(phase:.completed, offers:cached,
                    freshness:await self.freshness(of:cached), reason:result.reason ?? "No updated retailer observation", selection:cachedSelection,resolvedProduct:cachedProduct))
            } else {
                let current = await store.offers(for:key) ?? result.offers
                continuation.yield(OfferLookupUpdate(phase:.completed, offers:current,
                    freshness:await self.freshness(of:current), reason:result.reason, selection:await store.selection(for:key) ?? result.selection,
                    resolvedProduct:await store.resolvedProduct(for:key,original:product) ?? result.resolvedProduct,
                    listingPreview:current.isEmpty ? result.listingPreview : nil))
            }
            continuation.finish()
        } catch {
            if let cached {
                continuation.yield(OfferLookupUpdate(phase:.completed, offers:cached,
                    freshness:await self.freshness(of:cached), reason:"Refresh failed; showing saved observation", selection:cachedSelection,resolvedProduct:cachedProduct))
                continuation.finish()
            } else { continuation.finish(throwing:error) }
        }
    }

    private func freshness(of offers: [Offer]) async -> Freshness {
        let now = clock()
        // A rollback must not turn a future observation into a current offer.
        if offers.contains(where:{ ($0.observedAt ?? .distantPast) > now }) { return .historical }
        guard let effective = try? await store.effectiveNow(now) else { return .historical }
        return OfferFreshness.classify(offers:offers, now:effective)
    }

    private func refresh(_ product: ProductIdentity, key: String) async throws -> OfferLookupUpdate {
        if let existing = inFlight[key] { return try await existing.value }
        let task = Task { [inner, store, clock] in
            var terminal: OfferLookupUpdate?
            for try await update in inner.offers(for:product) {
                if update.isTerminal { terminal = update }
                else if !update.offers.isEmpty { await self.publish(update, key:key) }
            }
            guard var result = terminal else { throw AdapterError.invalidResponse }
            if let incoming = result.selection, incoming.alternatives.isEmpty,
               let previous = await store.selection(for:key), !previous.alternatives.isEmpty {
                let retained = OfferSelection(scanned:incoming.scanned ?? previous.scanned, alternatives:previous.alternatives)
                result = OfferLookupUpdate(phase:.completed, reason:result.reason ?? "Showing a saved counterpart observation", selection:retained,resolvedProduct:result.resolvedProduct)
            }
            if !result.offers.isEmpty { try? await store.save(offers:result.offers, for:key, now:clock(), selection:result.selection,resolvedProduct:result.resolvedProduct) }
            else if result.reason == ContextDevOfferFinder.confirmedEmptyReason {
                try? await store.confirmEmpty(key, now:clock())
            }
            return result
        }
        inFlight[key] = task
        defer { inFlight[key] = nil }
        return try await task.value
    }

    private func publish(_ update: OfferLookupUpdate, key: String) async {
        let freshness = await freshness(of:update.offers)
        for continuation in subscribers[key]?.values ?? Dictionary<UUID,Continuation>().values {
            continuation.yield(OfferLookupUpdate(phase:.refreshing, offers:update.offers,
                freshness:freshness, reason:update.reason, selection:update.selection,resolvedProduct:update.resolvedProduct))
        }
    }
}
