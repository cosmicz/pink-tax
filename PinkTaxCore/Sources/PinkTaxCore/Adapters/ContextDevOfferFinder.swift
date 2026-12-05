import Foundation

public protocol ScopedOfferFinder: OfferFinder {
    func cacheNamespace(for product: ProductIdentity) -> String
}

public struct ContextDevOfferFinder: ScopedOfferFinder {
    /// Only an empty retailer search, rather than a failed scrape, permits negative caching.
    public static let confirmedEmptyReason = "No retailer search results"
    private let client: ContextDevClient
    private let retailer: RetailerConfiguration
    private let cache: OfferCacheStore?
    private let clock: @Sendable () -> Date

    public init(client: ContextDevClient, retailer: RetailerConfiguration = .target,
                cache: OfferCacheStore? = nil, clock: @escaping @Sendable () -> Date = { Date() }) {
        self.client = client; self.retailer = retailer; self.cache = cache; self.clock = clock
    }

    public func offers(for product: ProductIdentity) -> AsyncThrowingStream<OfferLookupUpdate, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                continuation.yield(OfferLookupUpdate(phase:.pending))
                do {
                    let result = try await lookup(product, refreshPages:false)
                    if !result.offers.isEmpty, result.freshness == .saved || result.freshness == .historical {
                        continuation.yield(OfferLookupUpdate(phase:.refreshing, offers:result.offers,
                            freshness:result.freshness, reason:result.reason, selection:result.selection,resolvedProduct:result.resolvedProduct))
                        do { continuation.yield(try await lookup(product, refreshPages:true)) }
                        catch is CancellationError { throw CancellationError() }
                        catch {
                            continuation.yield(OfferLookupUpdate(phase:.completed, offers:result.offers,
                                freshness:result.freshness, reason:"Refresh failed; showing saved observation", selection:result.selection,resolvedProduct:result.resolvedProduct))
                        }
                    } else { continuation.yield(result) }
                    continuation.finish()
                } catch { continuation.finish(throwing:error) }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func lookup(_ original: ProductIdentity, refreshPages: Bool) async throws -> OfferLookupUpdate {
        let retailer = self.retailer
        let key = OfferCacheStore.lookupKey(original,namespace:retailer.domain)
        let own = try await primaryPage(original,retailer:retailer,key:key,refreshPages:refreshPages)
        guard let page = own.page else {
            return OfferLookupUpdate(phase:.completed, reason:own.confirmedEmpty ? Self.confirmedEmptyReason : "No verified retailer product page",
                                   listingPreview:own.unconfirmed.map(preview))
        }
        let product = resolvedProduct(original,page:page,canonical:own.corroborated) ?? original
        let scanned = ContextOfferEvidence.offer(page:page, retailer:retailer, scanned:product,canonicalPrimary:own.corroborated)
        guard scanned.evidence.variantVerified else {
            return OfferLookupUpdate(phase:.completed,reason:"The exact scanned variant was not verified", listingPreview:preview(page))
        }
        let opposite: Audience
        switch scanned.evidence.marketedTo {
        case .women: opposite = .men
        case .men: opposite = .women
        default: return completed([scanned], reason:"No supported audience contrast",resolvedProduct:product)
        }
        do {
            let nominations = await cache?.catalogueCandidates(for:scanned,retailer:retailer) ?? []
            let alternativePage: ContextProductPage
            if !nominations.isEmpty {
                let verifyLive = refreshPages || OfferFreshness.classify(observedAt:page.observedAt,now:clock()) == .fresh
                guard let confirmed = try await seededCounterpart(nominations,scanned:scanned,retailer:retailer,verifyLive:verifyLive) else {
                    return completed([scanned],reason:"Seeded counterpart could not be verified online",resolvedProduct:product)
                }
                alternativePage = confirmed
            } else {
                let other = try await self.page(query:counterpartQuery(for:product, scanned:scanned), audience:opposite,
                    retailer:retailer, pinKey:key + "|alternative", scanned:nil, refreshPages:refreshPages, preferredCount:scanned.unitCount)
                guard let found = other.page else { return completed([scanned], reason:"No counterpart product page was verified",resolvedProduct:product) }
                alternativePage = found
            }
            let alternative = ContextOfferEvidence.offer(page:alternativePage, retailer:retailer, scanned:nil)
            guard scanned.sku != alternative.sku || scanned.sku == nil, scanned.url != alternative.url else {
                return completed([scanned], reason:"Counterpart search returned the same product",resolvedProduct:product)
            }
            return completed([scanned,alternative],resolvedProduct:product)
        } catch is CancellationError { throw CancellationError() }
        catch { return completed([scanned], reason:"Counterpart lookup failed; showing the scanned observation",resolvedProduct:product) }
    }

    private func preview(_ page: ContextProductPage) -> RetailerListingPreview {
        let heading = page.h1?.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = heading.flatMap { $0.isEmpty ? nil : $0 } ?? page.product.name
        return RetailerListingPreview(title: title, retailer: retailer.name, url: page.url,
                                      priceCents: page.priceCents, observedAt: page.observedAt)
    }

    private struct PrimaryResolution {
        var unconfirmed: ContextProductPage? = nil
        let page: ContextProductPage?
        let confirmedEmpty: Bool
        let corroborated: Bool
    }

    private func primaryPage(_ product: ProductIdentity, retailer: RetailerConfiguration, key: String, refreshPages: Bool) async throws -> PrimaryResolution {
        if let seed = await cache?.primaryPage(for:product,retailer:retailer) {
            let fresh = try await productPage(url:seed.url,refresh:true)
            let entry = SeedCatalogue.Entry(page:fresh,retailer:retailer)
            guard SeedCatalogue.primary(entries:[entry],product:product) != nil else {
                return PrimaryResolution(unconfirmed:fresh,page:nil,confirmedEmpty:false,corroborated:false)
            }
            return PrimaryResolution(page:fresh,confirmedEmpty:false,corroborated:true)
        }
        let result = try await page(query:query(for:product),audience:product.marketedTo,retailer:retailer,
            pinKey:key+"|scanned",scanned:product,refreshPages:refreshPages)
        return PrimaryResolution(page:result.page,confirmedEmpty:result.confirmedEmpty,corroborated:false)
    }

    private func resolvedProduct(_ product: ProductIdentity, page: ContextProductPage, canonical: Bool) -> ProductIdentity? {
        guard canonical, product.specs?.format == nil || product.specs?.format == "unknown" else { return nil }
        let offer = ContextOfferEvidence.offer(page:page,retailer:retailer,scanned:nil)
        guard let count = product.unitCount, count == offer.unitCount, let unit = offer.evidence.unitName,
              let specs = offer.evidence.specs else { return nil }
        return ResolvedForm(count:count,unit:unit,specs:specs,
            evidence:Evidence(quote:page.product.name,source:page.url.absoluteString)).applying(to:product)
    }

    private func seededCounterpart(_ candidates: [ContextProductPage], scanned: Offer, retailer: RetailerConfiguration, verifyLive: Bool) async throws -> ContextProductPage? {
        if !verifyLive { return candidates.first }
        for candidate in candidates.prefix(2) {
            do {
                let page = try await productPage(url:candidate.url,refresh:true)
                let offer = ContextOfferEvidence.offer(page:page,retailer:retailer,scanned:nil)
                guard offer.evidence.unitName == scanned.evidence.unitName,
                      offer.evidence.specs?.format == scanned.evidence.specs?.format,
                      offer.evidence.marketedTo != scanned.evidence.marketedTo,
                      [.women,.men,.unmarked].contains(offer.evidence.marketedTo),
                      offer.evidence.quantityVerified, offer.availability.isAvailable else { continue }
                return page
            }
            catch AdapterError.invalidProduct { continue }
            catch AdapterError.unavailableProduct { continue }
        }
        return nil
    }

    private func page(query: String, audience: Audience, retailer: RetailerConfiguration,
                      pinKey: String, scanned: ProductIdentity?, refreshPages: Bool, preferredCount: Int? = nil) async throws -> (page: ContextProductPage?, confirmedEmpty: Bool) {
        if let pin = try? await cache?.pin(for:pinKey, now:clock()), retailer.contains(pin.url) {
            do {
                let page = try await productPage(url:pin.url, refresh:refreshPages)
                let offer = ContextOfferEvidence.offer(page:page, retailer:retailer, scanned:scanned)
                if (audience == .unknown || offer.evidence.marketedTo == audience),
                   (scanned == nil || offer.evidence.variantVerified),
                   pin.sku == (page.product.sku ?? page.productPin), pin.variant == offer.evidence.selectedVariant { return (page,false) }
            } catch is CancellationError { throw CancellationError() }
            catch let error as AdapterError {
                if error != .invalidProduct { throw error }
            }
            try? await cache?.invalidatePin(for:pinKey)
        }
        let results = try await client.search(query:query, domain:retailer.domain)
        guard !results.isEmpty else { return (nil,true) }
        let candidates = results.enumerated().filter { _, result in
            retailer.contains(result.url) && TextEvidence.productPin(result.url) != nil
                && (audience == .unknown || TextEvidence.audience(in:result.title)?.value == audience)
        }.sorted { left, right in
            let leftCount = preferredCount != nil && TextEvidence.packCount(in:left.element.title)?.value == preferredCount
            let rightCount = preferredCount != nil && TextEvidence.packCount(in:right.element.title)?.value == preferredCount
            return leftCount != rightCount ? leftCount : left.offset < right.offset
        }.map(\.element)
        // Search rank nominates a page; no count, brand or audience is verified until the scrape.
        var unverified: ContextProductPage?
        for candidate in candidates.prefix(3) {
            do {
                let page = try await productPage(url:candidate.url, refresh:refreshPages)
                let offer = ContextOfferEvidence.offer(page:page, retailer:retailer, scanned:scanned)
                guard audience == .unknown || offer.evidence.marketedTo == audience else { continue }
                if scanned != nil, !offer.evidence.variantVerified {
                    if unverified == nil { unverified = page }
                    continue
                }
                if offer.evidence.variantVerified {
                    try? await cache?.setPin(ProductURLPin(url:page.url, sku:offer.sku,
                        variant:offer.evidence.selectedVariant, savedAt:clock()), for:pinKey)
                }
                return (page,false)
            } catch AdapterError.invalidProduct { continue }
            catch AdapterError.unavailableProduct { continue }
        }
        return (unverified,false)
    }

    private func productPage(url: URL, refresh: Bool) async throws -> ContextProductPage {
        if !refresh, let page = await cache?.page(for:url) { return page }
        let page = try await client.scrape(url:url, maxAgeMilliseconds:refresh ? 0 : ContextDevClient.maxAgeMilliseconds)
        try? await cache?.savePage(page)
        return page
    }

    private func query(for product: ProductIdentity) -> String {
        [product.brand,product.name,product.variant,product.unitCount.map { String($0)+" count" },product.unitName]
            .compactMap { $0 }.joined(separator:" ")
            .replacingOccurrences(of:#"\b(?:unbeatable|value pack)\b"#,with:"",options:[.regularExpression,.caseInsensitive])
    }
    private func counterpartQuery(for product: ProductIdentity, scanned: Offer) -> String {
        if let query = product.counterpartQuery { return query }
        let audience = scanned.evidence.marketedTo == .women ? "Men's" : "Women's"
        let blades = scanned.evidence.specs?.attributes["blades"].map { $0 + " blade" }
        let count = scanned.unitCount.map { String($0) + " count" }
        return [product.brand, audience, blades, scanned.evidence.specs?.format,
            scanned.evidence.unitName, count].compactMap { $0 }.joined(separator:" ")
    }
    public func cacheNamespace(for product: ProductIdentity) -> String { retailer.domain }
    private func completed(_ offers: [Offer], reason: String? = nil, resolvedProduct: ProductIdentity? = nil) -> OfferLookupUpdate {
        OfferLookupUpdate(phase:.completed, offers:offers, freshness:OfferFreshness.classify(offers:offers, now:clock()),
            reason:reason, selection:OfferSelection(scanned:offers.first, alternatives:Array(offers.dropFirst())),resolvedProduct:resolvedProduct)
    }
}
