import Foundation

public enum OfferFreshness {
    public static func classify(observedAt: Date?, now: Date) -> Freshness {
        guard let observedAt else { return .unknown }
        let age = now.timeIntervalSince(observedAt)
        if age < 0 || age >= 86_400 { return .historical }
        return age < 900 ? .fresh : .saved
    }
    public static func classify(offers: [Offer], now: Date) -> Freshness {
        guard !offers.isEmpty, offers.allSatisfy({ $0.observedAt != nil }) else { return .unknown }
        if offers.contains(where:{ $0.observedAt! > now }) { return .historical }
        return classify(observedAt:offers.compactMap(\.observedAt).min(), now:now)
    }
}

public struct ProductURLPin: Codable, Equatable, Sendable {
    public let url: URL
    public let sku: String?
    public let variant: String?
    public let savedAt: Date
    public init(url: URL, sku: String?, variant: String?, savedAt: Date) {
        self.url = url; self.sku = sku; self.variant = variant; self.savedAt = savedAt
    }
}

/// Offers own their observation time. Lookup records only reference the offer's full selling context.
public actor OfferCacheStore {
    private struct State: Codable {
        struct SelectionKeys: Codable { let scanned: String?; let alternatives: [String] }
        var version = 4
        var highWater = Date.distantPast
        var offers: [String: Offer] = [:]
        var lookups: [String: [String]] = [:]
        var selections: [String: SelectionKeys] = [:]
        var resolvedForms: [String:ResolvedForm]?
        var emptySearches: [String: Date] = [:]
        var pins: [String: ProductURLPin] = [:]
    }
    private var state: State
    private let fileURL: URL?
    private var pages: [String: ContextProductPage]
    private var catalogues: [String: [String:SeedCatalogue.Entry]] = [:]
    private struct CatalogueBuild {
        let id: UUID
        let task: Task<[String:SeedCatalogue.Entry],Never>
    }
    private var catalogueBuilds: [String:CatalogueBuild] = [:]
    private var catalogueDeltas: [String:[String:SeedCatalogue.Entry]] = [:]
    private var persistedHighWater: Date

    public init(fileURL: URL? = nil) {
        self.fileURL = fileURL
        if let fileURL, let data = try? Data(contentsOf:fileURL),
           let loaded = try? JSONDecoder().decode(State.self, from:data), (2...4).contains(loaded.version) { state = loaded }
        else { state = State() }
        state.version = 4
        persistedHighWater = state.highWater
        if let pageURL = fileURL?.appendingPathExtension("pages"), let data = try? Data(contentsOf:pageURL),
           let loaded = try? JSONDecoder().decode([String:ContextProductPage].self,from:data) { pages = loaded }
        else { pages = [:] }
    }

    public static var applicationSupportURL: URL {
        URL.applicationSupportDirectory.appendingPathComponent("PinkTax", isDirectory:true).appendingPathComponent("offers.json")
    }

    public func effectiveNow(_ now: Date) throws -> Date {
        if now > state.highWater { state.highWater = now }
        if state.highWater.timeIntervalSince(persistedHighWater) >= 60 { try persist() }
        return max(now, state.highWater)
    }

    public func offers(for key: String) -> [Offer]? {
        guard let keys = state.lookups[key] else { return nil }
        let offers = keys.compactMap { state.offers[$0] }
        return offers.count == keys.count && !offers.isEmpty ? offers : nil
    }

    public func selection(for key: String) -> OfferSelection? {
        guard let keys = state.selections[key] else { return nil }
        return OfferSelection(scanned:keys.scanned.flatMap { state.offers[$0] },
            alternatives:keys.alternatives.compactMap { state.offers[$0] })
    }

    public func resolvedProduct(for key: String, original: ProductIdentity) -> ProductIdentity? {
        state.resolvedForms?[key]?.applying(to:original)
    }

    public func save(offers: [Offer], for key: String, now: Date, selection: OfferSelection? = nil, resolvedProduct: ProductIdentity? = nil) throws {
        _ = try effectiveNow(now)
        guard !offers.isEmpty, offers.allSatisfy({ offer in
            offer.source == .web && offer.availability.isAvailable && (offer.priceCents ?? 0) > 0
                && offer.currency == "USD" && offer.observedAt != nil && offer.observedAt! <= now
        }) else { return }
        let keys = offers.map(Self.offerKey)
        for (offer, offerKey) in zip(offers, keys) {
            if let existing = state.offers[offerKey], existing.observedAt! > offer.observedAt! { continue }
            state.offers[offerKey] = offer
        }
        state.lookups[key] = keys
        if let selection {
            state.selections[key] = State.SelectionKeys(scanned:selection.scanned.map(Self.offerKey), alternatives:selection.alternatives.map(Self.offerKey))
        }
        if let product = resolvedProduct, let count = product.unitCount, let unit = product.unitName,
           let specs = product.specs, let evidence = product.formEvidence {
            if state.resolvedForms == nil { state.resolvedForms = [:] }
            state.resolvedForms?[key] = ResolvedForm(count:count,unit:unit,specs:specs,evidence:evidence)
        }
        state.emptySearches[key] = nil
        try persist()
    }

    public func confirmEmpty(_ key: String, now: Date) throws {
        let effective = try effectiveNow(now)
        state.emptySearches[key] = effective
        try persist()
    }

    public func isConfirmedEmpty(_ key: String, now: Date) throws -> Bool {
        let effective = try effectiveNow(now)
        guard let savedAt = state.emptySearches[key], savedAt <= now else { return false }
        return effective.timeIntervalSince(savedAt) < 120
    }

    public func setPin(_ pin: ProductURLPin, for key: String) throws {
        state.pins[key] = pin
        try persist()
    }
    public func pin(for key: String, now: Date) throws -> ProductURLPin? {
        let effective = try effectiveNow(now)
        guard let pin = state.pins[key], pin.savedAt <= now,
              effective.timeIntervalSince(pin.savedAt) < 604_800 else { return nil }
        return pin
    }
    public func invalidatePin(for key: String) throws {
        state.pins[key] = nil
        try persist()
    }

    public func page(for url: URL) -> ContextProductPage? { pages[Self.pageKey(url)] }
    public func catalogueCandidates(for scanned: Offer, retailer: RetailerConfiguration) async -> [ContextProductPage] {
        await prepareCatalogue(retailer:retailer)
        return SeedCatalogue.candidates(entries:Array(catalogues[retailer.domain]?.values ?? Dictionary<String,SeedCatalogue.Entry>().values),scanned:scanned)
    }

    public func primaryPage(for product: ProductIdentity, retailer: RetailerConfiguration) async -> ContextProductPage? {
        await prepareCatalogue(retailer:retailer)
        return SeedCatalogue.primary(entries:Array(catalogues[retailer.domain]?.values ?? Dictionary<String,SeedCatalogue.Entry>().values),product:product)
    }

    public func prepareCatalogue(retailer: RetailerConfiguration) async {
        if catalogues[retailer.domain] != nil { return }
        let build: CatalogueBuild
        if let pending = catalogueBuilds[retailer.domain] { build = pending }
        else {
            let snapshot = pages.filter { retailer.contains($0.value.url) }
            build = CatalogueBuild(id:UUID(),task:Task.detached(priority:.utility) {
                snapshot.mapValues { SeedCatalogue.Entry(page:$0,retailer:retailer) }
            })
            catalogueBuilds[retailer.domain] = build
        }
        let entries = await build.task.value
        if catalogueBuilds[retailer.domain]?.id == build.id {
            catalogues[retailer.domain] = entries.merging(catalogueDeltas[retailer.domain] ?? [:]) { _,new in new }
            catalogueBuilds[retailer.domain] = nil
            catalogueDeltas[retailer.domain] = nil
        }
    }

    public func savePage(_ page: ContextProductPage) throws {
        let key = Self.pageKey(page.url)
        if let previous = pages[key], previous.observedAt > page.observedAt { return }
        pages[key] = page
        updateCatalogue(page,key:key)
        try persistPages()
    }

    /// Invalid or failed rows cannot become observations. A seed never changes an observation time.
    @discardableResult
    public func mergeSeedPages(data: Data, now: Date) async throws -> Int {
        struct Header: Decodable { let url: URL; let http_date: String? }
        var imported = 0
        for line in data.split(separator:10) {
            let row = Data(line)
            guard let header = try? JSONDecoder().decode(Header.self, from:row),
                  RetailerConfiguration.target.contains(header.url) || RetailerConfiguration.walgreens.contains(header.url),
                  let page = try? ContextDevClient.decodePage(data:row, url:header.url, httpDate:header.http_date, now:now) else { continue }
            let key = Self.pageKey(page.url)
            if let previous = pages[key], previous.observedAt > page.observedAt { continue }
            pages[key] = page
            updateCatalogue(page,key:key)
            imported += 1
        }
        if imported > 0 { try persistPages() }
        _ = try effectiveNow(now)
        for retailer in [RetailerConfiguration.target,.walgreens] where pages.values.contains(where:{ retailer.contains($0.url) }) {
            await prepareCatalogue(retailer:retailer)
        }
        return imported
    }

    private static func pageKey(_ url: URL) -> String {
        let cleaned = TextEvidence.canonicalURL(url)
        guard let pin = TextEvidence.productPin(cleaned), let host = cleaned.host?.lowercased() else { return cleaned.absoluteString }
        let domain = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        let selectors = URLComponents(url:cleaned, resolvingAgainstBaseURL:false)?.queryItems?.sorted {
            ($0.name, $0.value ?? "") < ($1.name, $1.value ?? "")
        }.map { "\($0.name)=\($0.value ?? "")" } ?? []
        return encodedKey([domain,pin] + selectors)
    }

    private func updateCatalogue(_ page: ContextProductPage, key: String) {
        for retailer in [RetailerConfiguration.target,.walgreens] where retailer.contains(page.url) {
            if catalogues[retailer.domain] != nil { catalogues[retailer.domain]?[key] = SeedCatalogue.Entry(page:page,retailer:retailer) }
            else if catalogueBuilds[retailer.domain] != nil { catalogueDeltas[retailer.domain,default:[:]][key] = SeedCatalogue.Entry(page:page,retailer:retailer) }
        }
    }

    public static func lookupKey(_ product: ProductIdentity, namespace: String = "unspecified") -> String {
        // With no variant, retain the nomination as a disambiguator (e.g. moisture halo vs trimmer).
        let unresolvedVariant = product.variant == nil ? (product.searchQuery ?? "") : ""
        return encodedKey(["quantity-v2", namespace, normalized(product.brand ?? ""), normalized(product.name), normalized(product.variant ?? ""), product.unitName ?? "",
            product.unitCount.map(String.init) ?? "", product.marketedTo.rawValue, normalized(unresolvedVariant),
            product.specs?.category ?? "", product.specs?.format ?? "",
            product.specs?.attributes.sorted(by: { $0.key < $1.key }).map { "\($0.key)=\($0.value)" }.joined(separator:";") ?? ""])
    }
    private static func offerKey(_ offer: Offer) -> String {
        encodedKey([offer.retailer, offer.sku ?? offer.url.absoluteString, offer.evidence.selectedVariant ?? "",
            offer.context.seller, offer.context.store ?? "", offer.context.fulfilment, offer.currency, offer.context.terms])
    }
    private static func encodedKey(_ fields: [String]) -> String {
        String(decoding:(try? JSONEncoder().encode(fields)) ?? Data(), as:UTF8.self)
    }
    private static func normalized(_ text: String) -> String {
        text.lowercased().components(separatedBy:CharacterSet.alphanumerics.inverted).joined()
    }
    private func persist() throws {
        guard let fileURL else { return }
        try FileManager.default.createDirectory(at:fileURL.deletingLastPathComponent(), withIntermediateDirectories:true)
        try JSONEncoder().encode(state).write(to:fileURL, options:.atomic)
        persistedHighWater = state.highWater
    }
    private func persistPages() throws {
        guard let pageURL = fileURL?.appendingPathExtension("pages") else { return }
        try FileManager.default.createDirectory(at:pageURL.deletingLastPathComponent(), withIntermediateDirectories:true)
        try JSONEncoder().encode(pages).write(to:pageURL, options:.atomic)
    }
}
