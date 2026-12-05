import Foundation

public struct ContextSearchResult: Decodable, Sendable {
    public let url: URL
    public let title: String
    public let description: String?
}

public struct ContextProduct: Codable, Sendable {
    public let name: String
    public let description: String?
    public let brand: String?
    public let sku: String?
    public let price: Double?
    public let currency: String?
    public let availability: String?
    public let features: [String]?
    public let targetAudience: [String]?
}

public struct ContextProductPage: Codable, Sendable {
    public let product: ContextProduct
    public let url: URL
    public let priceCents: Int
    public let observedAt: Date
    public let h1: String?
    public let markdown: String?
    public var productPin: String? { TextEvidence.productPin(url) }
}

public struct ContextDevClient: Sendable {
    private let apiKey: String
    private let transport: any HTTPTransport
    private let limiter: RequestLimiter
    private let clock: @Sendable () -> Date
    private let sleep: @Sendable (TimeInterval) async throws -> Void
    public static let maxAgeMilliseconds = 900_000

    public init(apiKey: String, transport: any HTTPTransport = URLSessionTransport(),
                limiter: RequestLimiter = .shared, clock: @escaping @Sendable () -> Date = { Date() },
                sleep: @escaping @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }) {
        self.apiKey = apiKey; self.transport = transport; self.limiter = limiter
        self.clock = clock; self.sleep = sleep
    }

    public func search(query: String, domain: String) async throws -> [ContextSearchResult] {
        let (data, _) = try await post("search", body: ["query":query, "numResults":5, "includeDomains":[domain]])
        struct Row: Decodable {
            let result: ContextSearchResult?
            init(from decoder: any Decoder) throws { result = try? ContextSearchResult(from:decoder) }
        }
        struct Response: Decodable { let results: [Row] }
        guard let decoded = try? JSONDecoder().decode(Response.self, from:data) else { throw AdapterError.invalidResponse }
        let results = decoded.results.compactMap(\.result)
        // A malformed non-empty search is not a confirmed empty search.
        if !decoded.results.isEmpty && results.isEmpty { throw AdapterError.invalidResponse }
        return results
    }

    public func scrape(url: URL, maxAgeMilliseconds: Int = Self.maxAgeMilliseconds) async throws -> ContextProductPage {
        let (data, response) = try await post("scrape", body: ["url":url.absoluteString,
            "formats":["product":true, "markdown":true], "maxAgeMs":max(0, maxAgeMilliseconds)])
        return try Self.decodePage(data:data, url:url, httpDate:response.value(forHTTPHeaderField:"Date"), now:clock())
    }

    /// Seed files and HTTP replies pass through exactly the same validation and timestamp boundary.
    public static func decodePage(data: Data, url: URL, httpDate: String?, now: Date) throws -> ContextProductPage {
        guard let envelope = try? JSONDecoder().decode(ScrapeEnvelope.self, from:data) else { throw AdapterError.invalidResponse }
        if envelope.product?.data?.product?.availability == "out_of_stock" { throw AdapterError.unavailableProduct }
        if let canonical = envelope.metadata?.canonicalUrl, let requestedPin = TextEvidence.productPin(url),
           TextEvidence.productPin(canonical) != requestedPin { throw AdapterError.invalidProduct }
        guard envelope.product?.success == true, envelope.product?.data?.isProductPage == true,
              let product = envelope.product?.data?.product, let price = product.price,
              price.isFinite, price > 0, price * 100 < Double(Int.max), product.currency == "USD",
              ["in_stock", "limited_availability"].contains(product.availability) else { throw AdapterError.invalidProduct }
        let cents = Int((price * 100).rounded())
        guard cents > 0 else { throw AdapterError.invalidProduct }
        let age = envelope.cache_metadata?.age_ms
        let ageMilliseconds = age.map { $0.isFinite && $0 >= 0 ? $0 : Double(Self.maxAgeMilliseconds) }
            ?? Double(Self.maxAgeMilliseconds)
        let date = httpDate.flatMap(HTTPDate.parse) ?? now
        // Keep the requested query: a canonical tag can silently drop the selected variant.
        let cleanURL = TextEvidence.canonicalURL(url)
        return ContextProductPage(product: product, url: cleanURL, priceCents: cents,
            observedAt: date.addingTimeInterval(-ageMilliseconds / 1000),
            h1: envelope.metadata?.headings?.first(where: { $0.level == 1 })?.text
                ?? TextEvidence.heading(in: envelope.markdown?.data ?? ""), markdown: envelope.markdown?.data)
    }

    private func post(_ endpoint: String, body: [String: Any]) async throws -> (Data, HTTPURLResponse) {
        guard !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw AdapterError.missingKey("CONTEXT_DEV_API_KEY") }
        var request = URLRequest(url: URL(string: "https://api.context.dev/v1/web/\(endpoint)")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 45
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let frozenRequest = request
        for attempt in 0..<3 {
            let result = try await limiter.run { try await transport.send(frozenRequest) }
            let (data, response) = result
            if (200..<300).contains(response.statusCode) { return result }
            if response.statusCode == 429, attempt < 2 {
                let delay = response.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init)
                    ?? response.value(forHTTPHeaderField: "Retry-After").flatMap(HTTPDate.parse).map { $0.timeIntervalSince(clock()) }
                    ?? 1
                // Sleeping outside the permit lets other lookups make progress.
                try await sleep(delay.isFinite ? min(5, max(0, delay)) : 1)
                continue
            }
            struct Failure: Decodable { let error_code: String? }
            throw AdapterError.http(status: response.statusCode, code: (try? JSONDecoder().decode(Failure.self, from: data))?.error_code)
        }
        throw AdapterError.invalidResponse
    }
}

private struct ScrapeEnvelope: Decodable {
    struct ProductResult: Decodable {
        struct Payload: Decodable { let isProductPage: Bool?; let product: ContextProduct? }
        let success: Bool?
        let data: Payload?
    }
    struct Markdown: Decodable { let data: String? }
    struct Metadata: Decodable {
        struct Heading: Decodable { let level: Int; let text: String }
        let headings: [Heading]?
        let canonicalUrl: URL?
    }
    struct Cache: Decodable {
        let age_ms: Double?
        enum CodingKeys: String, CodingKey { case age_ms }
        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            age_ms = try? values.decode(Double.self, forKey: .age_ms)
        }
    }
    let product: ProductResult?
    let markdown: Markdown?
    let metadata: Metadata?
    let cache_metadata: Cache?
}
