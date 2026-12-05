import Foundation

public enum Audience: String, Codable, Sendable { case women, men, unmarked, unknown }

public struct Evidence: Codable, Equatable, Sendable {
    public let quote: String
    public let source: String
    public init(quote: String, source: String) { self.quote = quote; self.source = source }
    public var isPresent: Bool { !quote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !source.isEmpty }
}

/// Coordinates in the upright image, with the origin at the top left.
public struct NormalizedBox: Codable, Equatable, Sendable {
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }
    public var isValid: Bool {
        [x, y, width, height].allSatisfy(\.isFinite) && x >= 0 && y >= 0 && width > 0 && height > 0
            && x + width <= 1 && y + height <= 1
    }
}

/// The validated comparable attributes, not a claim of identical construction.
public struct ProductSpecs: Codable, Equatable, Sendable {
    public let category: String
    public let format: String
    public let attributes: [String: String]
    public init(category: String, format: String, attributes: [String: String] = [:]) {
        self.category = category; self.format = format; self.attributes = attributes
    }
}

public struct ProductIdentity: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let brand: String?
    public let name: String
    public let variant: String?
    public let unitCount: Int?
    public let unitName: String?
    public let marketedTo: Audience
    public let audienceEvidence: Evidence?
    public let specs: ProductSpecs?
    public let box: NormalizedBox?
    public let confidence: Double
    public let searchQuery: String?
    public let counterpartQuery: String?
    public let quantity: Quantity?
    public let formEvidence: Evidence?
    public init(id: String = UUID().uuidString, brand: String?, name: String, variant: String? = nil,
                unitCount: Int? = nil, unitName: String? = nil, marketedTo: Audience = .unknown,
                audienceEvidence: Evidence? = nil, specs: ProductSpecs? = nil,
                box: NormalizedBox? = nil, confidence: Double = 0, searchQuery: String? = nil, counterpartQuery: String? = nil,
                quantity: Quantity? = nil, formEvidence: Evidence? = nil) {
        self.id = id; self.brand = brand; self.name = name; self.variant = variant
        self.unitCount = unitCount; self.unitName = unitName; self.marketedTo = marketedTo
        self.audienceEvidence = audienceEvidence; self.specs = specs; self.box = box; self.confidence = confidence
        self.searchQuery = searchQuery; self.counterpartQuery = counterpartQuery
        self.quantity = quantity; self.formEvidence = formEvidence

    }
}

public enum Availability: String, Codable, Sendable {
    case inStock, limitedAvailability, outOfStock, unknown
    public var isAvailable: Bool { self == .inStock || self == .limitedAvailability }
}
public enum OfferSource: String, Codable, Sendable { case web, manual }

public enum SellerBasis: String, Codable, Sendable { case explicit, inferred, unresolved }

public struct OfferContext: Codable, Equatable, Sendable {
    public let seller: String
    public let store: String?
    public let fulfilment: String
    public let terms: String
    public let sellerBasis: SellerBasis
    public let sellerEvidence: Evidence?
    public let market: String?
    public init(seller: String, store: String? = nil, fulfilment: String, terms: String, sellerBasis: SellerBasis = .explicit, sellerEvidence: Evidence? = nil, market: String? = nil) {
        self.seller = seller; self.store = store; self.fulfilment = fulfilment; self.terms = terms
        self.sellerBasis = sellerBasis; self.sellerEvidence = sellerEvidence; self.market = market
    }
}

/// Adapters must confirm quantity and selected variant on the product page.
public struct OfferEvidence: Codable, Equatable, Sendable {
    public let brand: String?
    public let selectedVariant: String?
    public let variantVerified: Bool
    public let unitName: String?
    public let quantityVerified: Bool
    public let specs: ProductSpecs?
    public let marketedTo: Audience
    public let audienceEvidence: Evidence?
    public let source: String
    public let details: String
    public let quantity: Quantity?
    public let brandFamily: String?
    public init(brand: String? = nil, selectedVariant: String? = nil, variantVerified: Bool = false,
                unitName: String? = nil, quantityVerified: Bool = false, specs: ProductSpecs? = nil,
                marketedTo: Audience = .unknown, audienceEvidence: Evidence? = nil, source: String = "", details: String = "", quantity: Quantity? = nil, brandFamily: String? = nil) {
        self.brand = brand; self.selectedVariant = selectedVariant; self.variantVerified = variantVerified
        self.unitName = unitName; self.quantityVerified = quantityVerified; self.specs = specs
        self.marketedTo = marketedTo; self.audienceEvidence = audienceEvidence; self.source = source; self.details = details; self.quantity = quantity; self.brandFamily = brandFamily
    }
}

public struct Offer: Codable, Equatable, Identifiable, Sendable {
    public let title: String
    public let retailer: String
    public let sku: String?
    public let url: URL
    public let priceCents: Int?
    public let currency: String
    public let unitCount: Int?
    public let availability: Availability
    public let context: OfferContext
    public let observedAt: Date?
    public let source: OfferSource
    public let evidence: OfferEvidence
    public let isSale: Bool
    public let regularPriceCents: Int?
    public let priceEvidence: Evidence?
    public var id: String { identityKey }
    public init(title: String, retailer: String, sku: String?, url: URL, priceCents: Int?, currency: String = "USD",
                unitCount: Int?, availability: Availability, context: OfferContext, observedAt: Date?,
                source: OfferSource = .web, evidence: OfferEvidence, isSale: Bool = false,
                regularPriceCents: Int? = nil, priceEvidence: Evidence? = nil) {
        self.title = title; self.retailer = retailer; self.sku = sku; self.url = url
        self.priceCents = priceCents; self.currency = currency; self.unitCount = unitCount
        self.availability = availability; self.context = context; self.observedAt = observedAt
        self.source = source; self.evidence = evidence
        self.isSale = isSale; self.regularPriceCents = regularPriceCents; self.priceEvidence = priceEvidence
    }

    private enum CodingKeys: String, CodingKey {
        case title,retailer,sku,url,priceCents,currency,unitCount,availability,context,observedAt,source,evidence
        case isSale,regularPriceCents,priceEvidence
    }
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy:CodingKeys.self)
        self.init(title:try values.decode(String.self,forKey:.title),retailer:try values.decode(String.self,forKey:.retailer),
            sku:try values.decodeIfPresent(String.self,forKey:.sku),url:try values.decode(URL.self,forKey:.url),
            priceCents:try values.decodeIfPresent(Int.self,forKey:.priceCents),currency:try values.decode(String.self,forKey:.currency),
            unitCount:try values.decodeIfPresent(Int.self,forKey:.unitCount),availability:try values.decode(Availability.self,forKey:.availability),
            context:try values.decode(OfferContext.self,forKey:.context),observedAt:try values.decodeIfPresent(Date.self,forKey:.observedAt),
            source:try values.decode(OfferSource.self,forKey:.source),evidence:try values.decode(OfferEvidence.self,forKey:.evidence),
            isSale:try values.decodeIfPresent(Bool.self,forKey:.isSale) ?? false,
            regularPriceCents:try values.decodeIfPresent(Int.self,forKey:.regularPriceCents),
            priceEvidence:try values.decodeIfPresent(Evidence.self,forKey:.priceEvidence))
    }
}

public enum Freshness: String, Codable, Sendable { case fresh, saved, historical, unknown }
public enum LookupPhase: String, Codable, Sendable { case pending, refreshing, completed }

/// Roles belong to this lookup, rather than to an offer or a per-scan UUID.
public struct OfferSelection: Codable, Equatable, Sendable {
    public let scanned: Offer?
    public let alternatives: [Offer]
    public init(scanned: Offer?, alternatives: [Offer]) { self.scanned = scanned; self.alternatives = alternatives }
}

/// A retailer search result that has not been matched to the photographed pack.
public struct RetailerListingPreview: Sendable {
    public let title: String
    public let retailer: String
    public let url: URL
    public let priceCents: Int
    public let observedAt: Date
}

public struct OfferLookupUpdate: Sendable {
    public let listingPreview: RetailerListingPreview?
    public let phase: LookupPhase
    public let selection: OfferSelection?
    public let offers: [Offer]
    public let freshness: Freshness
    public let reason: String?
    public let resolvedProduct: ProductIdentity?
    public var isTerminal: Bool { phase == .completed }
    public init(phase: LookupPhase, offers: [Offer] = [], freshness: Freshness = .unknown, reason: String? = nil, selection: OfferSelection? = nil, resolvedProduct: ProductIdentity? = nil, listingPreview: RetailerListingPreview? = nil) {
        self.listingPreview = listingPreview
        self.phase = phase; self.selection = selection
        self.offers = selection.map { ($0.scanned.map { [$0] } ?? []) + $0.alternatives } ?? offers
        self.freshness = freshness; self.reason = reason
        self.resolvedProduct = resolvedProduct
    }
}

public enum ComparisonPresentation: String, Codable, Sendable {
    case verifiedPremium, conditionalGap, conditionalUnitGap, conditionalUnitPrices, equal, cheaper, saved, historical, unresolved
}

public enum Verdict: Codable, Equatable, Sendable {
    case premium, cheaper, equal
    case inconclusive(reason: String)
    case cannotCompare(reason: String)
}

public struct PriceGap: Codable, Equatable, Sendable {
    /// Signed pack difference: scanned minus alternative. Positive means scanned costs more.
    public let packDifferenceCents: Int
    public let percent: Double
    public let quantity: Int?
    public let amount: Quantity?
    public let unitName: String
    public init(packDifferenceCents: Int, percent: Double, quantity: Int?, unitName: String, amount: Quantity? = nil) {
        self.packDifferenceCents = packDifferenceCents; self.percent = percent
        self.quantity = quantity; self.unitName = unitName
        self.amount = amount ?? quantity.flatMap { Quantity(amount: String($0), kind: .count) }
    }
}

public struct Comparison: Codable, Equatable, Identifiable, Sendable {
    public let product: ProductIdentity
    public let scanned: Offer?
    public let alternative: Offer?
    public let verdict: Verdict
    public let gap: PriceGap?
    public let suitability: SuitabilityJudgment?
    public let unitGap: UnitPriceGap?
    public let unitPrices: UnitPricePair?
    public var id: String { (scanned?.id ?? product.id) + "=>" + (alternative?.id ?? "missing") }
    public var observedAt: Date? {
        guard let a = scanned?.observedAt, let b = alternative?.observedAt else { return nil }
        return min(a, b)
    }
    public init(product: ProductIdentity, scanned: Offer?, alternative: Offer?, verdict: Verdict, gap: PriceGap? = nil, suitability: SuitabilityJudgment? = nil, unitGap: UnitPriceGap? = nil, unitPrices: UnitPricePair? = nil) {
        self.product = product; self.scanned = scanned; self.alternative = alternative
        self.verdict = verdict; self.gap = gap; self.suitability = suitability; self.unitGap = unitGap; self.unitPrices = unitPrices
    }
}

public struct DodgedItem: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let comparison: Comparison
    public let potentialSavingsCents: Int
    public let savedAt: Date
    public init(id: String, comparison: Comparison, potentialSavingsCents: Int, savedAt: Date) {
        self.id = id; self.comparison = comparison; self.potentialSavingsCents = potentialSavingsCents; self.savedAt = savedAt
    }
}
public enum DodgeSaveResult: Equatable, Sendable {
    case saved(DodgedItem), alreadySaved(DodgedItem), rejected(reason: String)
}

extension OfferEvidence {
    private enum CodingKeys: String, CodingKey {
        case brand, selectedVariant, variantVerified, unitName, quantityVerified, specs, marketedTo, audienceEvidence, source, details, quantity, brandFamily
    }
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(brand: try values.decodeIfPresent(String.self, forKey: .brand),
            selectedVariant: try values.decodeIfPresent(String.self, forKey: .selectedVariant),
            variantVerified: try values.decodeIfPresent(Bool.self, forKey: .variantVerified) ?? false,
            unitName: try values.decodeIfPresent(String.self, forKey: .unitName),
            quantityVerified: try values.decodeIfPresent(Bool.self, forKey: .quantityVerified) ?? false,
            specs: try values.decodeIfPresent(ProductSpecs.self, forKey: .specs),
            marketedTo: try values.decodeIfPresent(Audience.self, forKey: .marketedTo) ?? .unknown,
            audienceEvidence: try values.decodeIfPresent(Evidence.self, forKey: .audienceEvidence),
            source: try values.decodeIfPresent(String.self, forKey: .source) ?? "",
            details: try values.decodeIfPresent(String.self, forKey: .details) ?? "",
            quantity: try values.decodeIfPresent(Quantity.self, forKey: .quantity),
            brandFamily: try values.decodeIfPresent(String.self, forKey: .brandFamily))
    }
}

extension OfferContext {
    private enum CodingKeys: String, CodingKey { case seller, store, fulfilment, terms, sellerBasis, sellerEvidence, market }
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let seller = try values.decodeIfPresent(String.self, forKey: .seller) ?? ""
        self.init(seller: seller, store: try values.decodeIfPresent(String.self, forKey: .store),
            fulfilment: try values.decodeIfPresent(String.self, forKey: .fulfilment) ?? "",
            terms: try values.decodeIfPresent(String.self, forKey: .terms) ?? "",
            sellerBasis: try values.decodeIfPresent(SellerBasis.self, forKey: .sellerBasis) ?? (seller.isEmpty ? .unresolved : .explicit),
            sellerEvidence: try values.decodeIfPresent(Evidence.self, forKey: .sellerEvidence),
            market: try values.decodeIfPresent(String.self, forKey: .market))
    }
}
