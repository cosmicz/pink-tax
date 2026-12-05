import Foundation

enum SeedCatalogue {
    private struct PrimaryCandidate {
        let entry: Entry
        let score: Double
        let consistency: Double
    }
    struct Entry: Sendable {
        let page: ContextProductPage
        let productID: String
        let brandFamily: String
        let audience: Audience
        let unit: String?
        let count: Int?
        let blades: String?
        let format: String?
        let terms: String
        let available: Bool
        let quantityVerified: Bool
        let primaryWords: Set<String>
        let brandText: String

        init(page: ContextProductPage, retailer: RetailerConfiguration) {
            let offer = ContextOfferEvidence.offer(page:page,retailer:retailer,scanned:nil)
            self.page = page; productID = offer.sku ?? page.productPin ?? page.url.absoluteString
            brandFamily = SeedCatalogue.brandFamily(offer.evidence.brand)
            audience = offer.evidence.marketedTo; unit = offer.evidence.unitName; count = offer.unitCount
            blades = offer.evidence.specs?.attributes["blades"]; format = offer.evidence.specs?.format
            terms = offer.context.terms; available = offer.availability.isAvailable
            quantityVerified = offer.evidence.quantityVerified
            let titleBrand = [page.product.name,page.h1 ?? "",offer.evidence.brand ?? ""].joined(separator:" ")
            primaryWords = SeedCatalogue.words(titleBrand+" "+(page.product.features ?? []).joined(separator:" "))
            brandText = SeedCatalogue.canonicalBrand(titleBrand)
        }
    }

    static func primary(entries: [Entry], product: ProductIdentity) -> ContextProductPage? {
        let family = brandFamily(product.brand)
        let allVariantWords = words(product.variant ?? "")
        let variant = identityVariantWords(product.variant ?? "",product:product)
        // Quantity is checked structurally; query numerals and slogans are not identity evidence.
        let label = words(product.searchQuery ?? [product.brand,product.name,product.variant].compactMap { $0 }.joined(separator:" "))
            .subtracting(allVariantWords).subtracting(["unbeatable"]).filter { !$0.allSatisfy(\.isNumber) || Int($0) != product.unitCount }
        let brand = canonicalBrand(product.brand ?? "")
        // Slogans are not product lines; form and blade contradictions have separate gates.
        let line = words(product.name).subtracting(["razor","disposable","blade","unbeatable","value","pack"]).filter { !$0.allSatisfy(\.isNumber) }
        guard !family.isEmpty, !label.isEmpty, label.union(variant).count >= 3, let count = product.unitCount, count > 0 else { return nil }
        let eligible: [Entry] = entries.filter { entry in
            let knownFormat = product.specs?.format
            let formMatches = knownFormat == nil || knownFormat == "unknown" || knownFormat == entry.format
            let audienceMatches = product.marketedTo == .unknown || product.marketedTo == entry.audience
            guard entry.brandFamily == family, count == entry.count, formMatches, audienceMatches,
                  !brand.isEmpty, entry.brandText.contains(brand), entry.quantityVerified else { return false }
            guard bladeCountsAgree(product,page:entry.page) else { return false }
            guard line.isSubset(of:words(ContextOfferEvidence.productBody(entry.page))) else { return false }
            let selectedWords = variant.isEmpty ? Set<String>() : words(ContextOfferEvidence.productBody(entry.page))
            return variant.isSubset(of:selectedWords)
        }
        let candidates: [PrimaryCandidate] = eligible.map { entry in
            let ownWords = words(ContextOfferEvidence.productBody(entry.page)).union(entry.primaryWords)
            return PrimaryCandidate(entry:entry,score:Double(label.intersection(entry.primaryWords).count)/Double(label.count),
                consistency:Double(label.intersection(ownWords).count)/Double(label.count))
        }
        let ranked = candidates.filter { $0.consistency >= 0.75 }.sorted { left,right in
            if left.score != right.score { return left.score > right.score }
            return left.entry.productID < right.entry.productID
        }
        guard let best = ranked.first,
              ranked.count == 1 || best.score - ranked[1].score >= 0.15 else { return nil }
        return best.entry.page
    }

    static func candidates(entries: [Entry], scanned: Offer) -> [ContextProductPage] {
        let opposite: Audience = scanned.evidence.marketedTo == .women ? .men : .women
        let family = brandFamily(scanned.evidence.brand)
        let candidates = entries.filter { entry in
            entry.productID != scanned.sku && entry.page.url != scanned.url && entry.unit == scanned.evidence.unitName
                && entry.format != nil && entry.format != "unknown" && entry.format == scanned.evidence.specs?.format
                && (entry.audience == opposite || entry.audience == .unmarked) && entry.quantityVerified && entry.available
        }
        let sameFamilyAndCount = candidates.filter { !$0.brandFamily.isEmpty && $0.brandFamily == family && $0.count == scanned.unitCount }
        let sameFamily = candidates.filter { !$0.brandFamily.isEmpty && $0.brandFamily == family }
        let preferred = sameFamilyAndCount.isEmpty ? (sameFamily.isEmpty ? candidates : sameFamily) : sameFamilyAndCount
        return preferred.sorted { left,right in
            let leftCount = left.count == scanned.unitCount, rightCount = right.count == scanned.unitCount
            if leftCount != rightCount { return leftCount }
            let leftFamily = left.brandFamily == family && !family.isEmpty, rightFamily = right.brandFamily == family && !family.isEmpty
            if leftFamily != rightFamily { return leftFamily }
            let leftTerms = left.terms == scanned.context.terms, rightTerms = right.terms == scanned.context.terms
            if leftTerms != rightTerms { return leftTerms }
            let leftBlades = left.blades == scanned.evidence.specs?.attributes["blades"], rightBlades = right.blades == scanned.evidence.specs?.attributes["blades"]
            if leftBlades != rightBlades { return leftBlades }
            let leftDistance = abs((left.count ?? 0) - (scanned.unitCount ?? 0)), rightDistance = abs((right.count ?? 0) - (scanned.unitCount ?? 0))
            if leftDistance != rightDistance { return leftDistance < rightDistance }
            return left.productID < right.productID
        }.map(\.page)
    }

    private static func brandFamily(_ value: String?) -> String {
        TextEvidence.brandFamily(value)
    }

    private static func words(_ text: String) -> Set<String> {
        let stop: Set<String> = ["for","with","and","the","of","a","ct","ea","count","value","pack","pk"]
        let withoutQuantity = text.replacingOccurrences(of:#"\b\d+(?:\.0)?\s*[- ]?(?:ct|count|ea|pack|pk|razors?)\b"#,with:"",options:[.regularExpression,.caseInsensitive])
        return Set(withoutQuantity.lowercased().components(separatedBy:CharacterSet.alphanumerics.inverted).compactMap { word in
            guard !word.isEmpty,!stop.contains(word) else { return nil }
            if word == "bladed" { return "blade" }
            return word.count > 3 && word.hasSuffix("s") ? String(word.dropLast()) : word
        })
    }
    private static func canonicalBrand(_ text: String) -> String {
        text.lowercased().components(separatedBy:CharacterSet.alphanumerics.inverted).joined()
    }

    static func identityVariantWords(_ text: String, product: ProductIdentity) -> Set<String> {
        let tokens = words(text)
        guard product.unitName == "razor" || product.specs?.category.localizedCaseInsensitiveContains("razor") == true else { return tokens }
        let claims: Set<String> = ["aloe","vera","with","a","of","blade","bladed","blades","vitamin","e","strip","moisture","touch"]
        return tokens.filter { !claims.contains($0) && !$0.allSatisfy(\.isNumber) }
    }

    static func bladeCountsAgree(_ product: ProductIdentity, page: ContextProductPage) -> Bool {
        let photo = TextEvidence.blades(in:[product.name,product.variant ?? ""].joined(separator:" "))?.value
            ?? product.specs?.attributes["blades"].flatMap(Int.init)
        let ownText = ContextOfferEvidence.productBody(page)
        guard let photo, let listed = TextEvidence.blades(in:ownText)?.value else { return true }
        return photo == listed
    }
}
