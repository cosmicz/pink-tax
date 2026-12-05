import Foundation

public struct RetailerConfiguration: Sendable {
    public let name: String
    public let domain: String
    public static let target = RetailerConfiguration(name:"Target", domain:"target.com")
    public static let walgreens = RetailerConfiguration(name:"Walgreens", domain:"walgreens.com")
    public init(name: String, domain: String) { self.name = name; self.domain = domain.lowercased() }
    func contains(_ url: URL) -> Bool {
        guard url.scheme == "https", let host = url.host?.lowercased() else { return false }
        return host == domain || host.hasSuffix("." + domain)
    }
}

enum ContextOfferEvidence {
    static func offer(page: ContextProductPage, retailer: RetailerConfiguration, scanned: ProductIdentity?, canonicalPrimary: Bool = false) -> Offer {
        let title = [page.product.name, page.h1 ?? ""].joined(separator:"\n")
        let selectedText = title + "\n" + selectedSize(in:page.markdown ?? "")
        let packCount = TextEvidence.packCount(in:selectedText)
        let audience = TextEvidence.audience(in:title)
        let brand = page.product.brand ?? TextEvidence.pageBrand(in:page.markdown ?? "")?.value
            ?? TextEvidence.brand(in:title)?.value ?? scanned?.brand.flatMap { TextEvidence.leadingBrand($0,in:page.product.name)?.value }
        let body = productBody(page)
        let contents = TextEvidence.kitContents(in:page.product.name,description:page.product.description ?? "",features:page.product.features ?? [])
        let refill = title.range(of:#"\b(?:refills?|cartridges?)\b"#,options:[.regularExpression,.caseInsensitive]) != nil
        let titledKit = title.range(of:#"\b(?:kit|set|handle)\b|\brazor\s+with\b"#,options:[.regularExpression,.caseInsensitive]) != nil
        let kit = contents != nil || titledKit
        let selectedDescription = ([page.product.description ?? ""] + (page.product.features ?? [])).joined(separator:"\n")
        let format = kit ? "starter kit" : (refill ? "cartridge" : (TextEvidence.format(in:title) ?? TextEvidence.format(in:selectedDescription))?.value ?? "unknown")
        let blades = TextEvidence.blades(in:title)
        let razor = title.range(of:#"\brazors?\b"#, options:[.regularExpression,.caseInsensitive]) != nil
        let unitName: String? = razor ? (kit ? "starter kit" : (refill ? "cartridge" : "razor")) : nil
        let count = kit ? (contents == nil ? nil : 1) : packCount?.value
        var attributes: [String: String] = [:]
        if let blades { attributes["blades"] = String(blades.value) }
        if let contents {
            attributes["handles"] = String(contents.handles.value)
            attributes["cartridges"] = String(contents.cartridges.value)
            attributes["contentsQuote"] = contents.handles.quote
            attributes["cartridgeCountQuote"] = contents.cartridges.quote
        }
        let specs = razor ? ProductSpecs(category:"razor", format:format, attributes:attributes) : nil
        let verifiedScan = scanned.map { identity in
            (canonicalPrimary && identity.unitCount != nil && identity.unitCount == count)
                || confirms(identity, page:page, count:count, audience:audience?.value, brand:brand)
        } ?? false
        let pageVariant = title.components(separatedBy:"\n").filter { !$0.isEmpty }.joined(separator:" · ")
        let variant = verifiedScan && !canonicalPrimary ? (scanned?.variant ?? pageVariant) : pageVariant
        let selling = sellingContext(page.markdown ?? "", retailer:retailer, source:page.url.absoluteString)
        let shipping = retailer.domain == "walgreens.com" ? TextEvidence.shipping(in:page.markdown ?? "",priceCents:page.priceCents) : nil
        let sale = TextEvidence.sale(in:page.markdown ?? "",priceCents:page.priceCents)
        let context: OfferContext
        if let shipping {
            let seller = selling.context.sellerBasis == .explicit ? selling.context.seller : retailer.name
            let market = "US online order" + (selling.context.market.map { " · " + $0 } ?? "")
            context = OfferContext(seller:seller,store:nil,fulfilment:"shipping",terms:sale == nil ? "single-pack price" : "sale price",
                sellerBasis:selling.context.sellerBasis == .explicit ? .explicit : .inferred,
                sellerEvidence:Evidence(quote:shipping.shippingQuote,source:page.url.absoluteString),market:market)
        } else { context = selling.context }
        let evidence = OfferEvidence(brand:brand, selectedVariant:variant,
            variantVerified:verifiedScan || (scanned == nil && count != nil && page.productPin != nil),
            unitName:unitName, quantityVerified:count != nil && unitName != nil, specs:specs,
            marketedTo:audience?.value ?? .unknown,
            audienceEvidence:audience.map { Evidence(quote:$0.quote, source:page.url.absoluteString) },
            source:page.url.absoluteString, details:OpenAISuitabilityJudge.redactMoney(body)
                + (context.sellerBasis != .inferred ? "" : (shipping == nil ? "\nSeller inferred from retailer-operated pickup at " + (context.store ?? "") : "\nSeller inferred from listed Walgreens shipping fulfillment")),brandFamily:TextEvidence.brandFamily(brand))
        return Offer(title:page.product.name, retailer:retailer.name, sku:page.product.sku ?? page.productPin,
            url:page.url, priceCents:page.priceCents, unitCount:count,
            availability:shipping != nil ? .inStock : (selling.pickupUnavailable ? .outOfStock : (page.product.availability == "in_stock" ? .inStock : .limitedAvailability)),
            context:context, observedAt:page.observedAt, evidence:evidence,
            isSale:sale != nil,regularPriceCents:sale?.regularPriceCents,
            priceEvidence:shipping.map { Evidence(quote:$0.priceQuote,source:page.url.absoluteString) }
                ?? sale.map { Evidence(quote:$0.quote,source:page.url.absoluteString) })
    }

    static func confirms(_ identity: ProductIdentity, page: ContextProductPage, count: Int?, audience: Audience?, brand: String?) -> Bool {
        guard SeedCatalogue.bladeCountsAgree(identity,page:page) else { return false }
        guard let expectedBrand = identity.brand, let brand,
              identity.unitCount != nil, identity.unitCount == count,
              identity.marketedTo == .unknown || identity.marketedTo == audience else { return false }
        let variant = identity.variant ?? identity.name
        let title = [page.product.name, page.h1 ?? "", selectedSize(in:page.markdown ?? ""),
            page.product.description ?? "", (page.product.features ?? []).joined(separator:" ")].joined(separator:" ")
        let normalizedBrand = canonicalBrand(expectedBrand)
        guard !normalizedBrand.isEmpty, canonicalBrand(brand + " " + title).contains(normalizedBrand) else { return false }
        // Quantity is checked separately; all other visible variant tokens need page support.
        let withoutCount = variant.replacingOccurrences(of:#"\b\d+(?:\.0)?\s*[- ]?(?:ct|count|ea)\b"#, with:"", options:[.regularExpression,.caseInsensitive])
        return SeedCatalogue.identityVariantWords(withoutCount,product:identity).isSubset(of:words(title))
    }

    static func selectedSize(in markdown: String) -> String {
        let pattern = #"(?im)^\s*(?:Size\s*[/&]\s*Count|Size|Count)\s*[:\n]\s*([^\n]+)"#
        guard let regex = try? NSRegularExpression(pattern:pattern),
              let match = regex.firstMatch(in:markdown, range:NSRange(markdown.startIndex..., in:markdown)),
              let range = Range(match.range(at:1), in:markdown) else { return "" }
        return String(markdown[range])
    }

    static func productBody(_ page: ContextProductPage) -> String {
        var text = page.markdown ?? ""
        if let heading = text.range(of:#"(?m)^#\s+"#, options:.regularExpression) { text = String(text[heading.lowerBound...]) }
        for marker in ["## Similar", "## Related", "## More to consider", "## Guest ratings", "## Reviews", "## Customers also", "## Frequently Bought Together", "Sponsored"] {
            if let end = text.range(of:marker, options:.caseInsensitive) { text = String(text[..<end.lowerBound]) }
        }
        return [page.product.name, page.h1 ?? "", page.product.description ?? "",
                (page.product.features ?? []).joined(separator:"\n"), String(text.prefix(8000))].joined(separator:"\n")
    }

    private struct SellingObservation {
        let context: OfferContext
        let pickupUnavailable: Bool
    }

    private static func sellingContext(_ text: String, retailer: RetailerConfiguration, source: String) -> SellingObservation {
        let lines = text.components(separatedBy:.newlines).map { $0.trimmingCharacters(in:.whitespacesAndNewlines) }
        let pickupLine = lines.first { $0.hasPrefix("Pickup at ") || $0.range(of:#"^\*{0,2}(?:In stock at|Out of stock at)\*{0,2}\s+"#, options:[.regularExpression,.caseInsensitive]) != nil }
        let pickup = pickupLine.map { $0.replacingOccurrences(of:#"^(?:Pickup at |\*{0,2}(?:In stock at|Out of stock at)\*{0,2}\s+)"#, with:"", options:[.regularExpression,.caseInsensitive]) }
        let ship = lines.first { $0.hasPrefix("Ship to ") }
        let seller = lines.first { $0.range(of:#"^Sold (?:and shipped |& shipped )?by\s+"#, options:[.regularExpression,.caseInsensitive]) != nil }
            .map { $0.replacingOccurrences(of:#"^Sold (?:and shipped |& shipped )?by\s+"#, with:"", options:[.regularExpression,.caseInsensitive]) }
        let selectedText = text.range(of:#"(?m)^#\s+"#,options:.regularExpression).map { String(text[$0.lowerBound...]) } ?? text
        let promotion = selectedText.components(separatedBy:.newlines).first { line in
            !line.localizedCaseInsensitiveContains("sitewide") && !line.localizedCaseInsensitiveContains("eligible items")
                && (line.contains("Target GiftCard with") || line.range(of:#"\b(?:Buy \d+, Get|\d+% OFF|with code)\b"#,options:[.regularExpression,.caseInsensitive]) != nil)
        }.map(TextEvidence.plainText)
        // Named retailer-operated pickup supports an inferred retail seller; shipping tabs do not.
        let basis: SellerBasis = seller != nil ? .explicit : (pickup == nil ? .unresolved : .inferred)
        let quote = seller != nil ? lines.first { $0.lowercased().hasPrefix("sold ") } : pickupLine
        let context = OfferContext(seller:seller ?? (pickup == nil ? "" : retailer.name), store:pickup,
            fulfilment:pickup == nil ? "" : "pickup", terms:promotion ?? (pickup == nil ? "" : "displayed single-item price before promotions"),
            sellerBasis:basis, sellerEvidence:quote.map { Evidence(quote:$0,source:source) },market:ship)
        return SellingObservation(context:context,pickupUnavailable:pickupLine?.range(of:"Out of stock at",options:.caseInsensitive) != nil)
    }

    private static func words(_ text: String) -> Set<String> {
        let stop: Set<String> = ["for","with","and","the","of","a"]
        return Set(text.lowercased().components(separatedBy:CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty && !stop.contains($0) })
    }
    private static func canonicalBrand(_ text: String) -> String {
        text.lowercased().components(separatedBy:CharacterSet.alphanumerics.inverted).joined()
    }
}
