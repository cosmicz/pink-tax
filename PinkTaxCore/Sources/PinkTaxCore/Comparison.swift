import Foundation

public enum UnitPriceMath {
    /// Exact integer cross-products determine direction; floating point is used only for the displayed percentage.
    public static func gap(scannedPriceCents: Int, scannedCount: Int, alternativePriceCents: Int,
                           alternativeCount: Int, unitName: String) -> PriceGap? {
        guard scannedPriceCents > 0, alternativePriceCents > 0, scannedCount > 0, alternativeCount > 0 else { return nil }
        let a = scannedPriceCents.multipliedReportingOverflow(by: alternativeCount)
        let b = alternativePriceCents.multipliedReportingOverflow(by: scannedCount)
        guard !a.overflow, !b.overflow else { return nil }
        let cross = a.partialValue.subtractingReportingOverflow(b.partialValue)
        guard !cross.overflow else { return nil }
        return PriceGap(packDifferenceCents: scannedPriceCents - alternativePriceCents,
                        percent: 100 * Double(cross.partialValue) / Double(b.partialValue),
                        quantity: scannedCount, unitName: unitName)
    }
}

public enum FreshnessPolicy {
    public static func freshness(of offer: Offer, at now: Date) -> Freshness {
        guard let observed = offer.observedAt else { return .unknown }
        let age = now.timeIntervalSince(observed)
        guard age.isFinite, age >= 0 else { return .unknown }
        if age < 900 { return .fresh }
        if age < 86_400 { return .saved }
        return .historical
    }

    public static func freshness(of comparison: Comparison, at now: Date) -> Freshness {
        guard let a = comparison.scanned, let b = comparison.alternative else { return .unknown }
        let states = [freshness(of: a, at: now), freshness(of: b, at: now)]
        if states.contains(.unknown) { return .unknown }
        if states.contains(.historical) { return .historical }
        if states.contains(.saved) { return .saved }
        return .fresh
    }
}

public struct DeterministicTwinMatcher: TwinMatcher {
    public init() {}

    /// A stale verdict remains factual history. Freshness independently controls presentation and saving.
    public func compare(product: ProductIdentity, scanned: Offer?, alternative: Offer?, suitability: SuitabilityJudgment?, now: Date) -> Comparison {
        func result(_ verdict: Verdict, gap: PriceGap? = nil, unitGap: UnitPriceGap? = nil, unitPrices: UnitPricePair? = nil) -> Comparison {
            Comparison(product: product, scanned: scanned, alternative: alternative, verdict: verdict, gap: gap, suitability: suitability, unitGap: unitGap, unitPrices: unitPrices)
        }
        guard let a = scanned, let b = alternative else { return result(.cannotCompare(reason: "Missing offer evidence")) }
        if let reason = eligibilityIssue(product: product, scanned: a, alternative: b) {
            return result(.cannotCompare(reason: reason))
        }
        if let verdict = kitQuantityVerdict(scanned: a, alternative: b) { return result(verdict) }
        if let reason = suitabilityIssue(suitability, scanned: a, alternative: b) {
            return result(.cannotCompare(reason: reason))
        }
        let firstQuantity = a.quantity!, secondQuantity = b.quantity!
        let unit = quantityUnitName(firstQuantity, countName: a.evidence.unitName)
        if suitability?.status == .conditional {
            let first = UnitPrice(priceCents: a.priceCents!, amount: firstQuantity)!
            let second = UnitPrice(priceCents: b.priceCents!, amount: secondQuantity)!
            let pair = UnitPricePair(scanned: first, alternative: second, unitName: unit)
            let conditions = suitability?.conditions ?? []
            let reason = "Conditional suitability: " + (suitability?.reason ?? "") + (conditions.isEmpty ? "" : "; " + conditions.joined(separator: "; "))
            return result(.inconclusive(reason: reason), unitPrices: pair)
        }
        if firstQuantity != secondQuantity {
            let observation: UnitPriceGap?
            if unitObservationAllowed(a) {
                observation = UnitPriceMath.unitGap(scannedPriceCents: a.priceCents!, scannedQuantity: firstQuantity,
                    alternativePriceCents: b.priceCents!, alternativeQuantity: secondQuantity, unitName: unit)
            } else { observation = nil }
            return result(.inconclusive(reason: "Different quantities; conditional unit observation only"), unitGap: observation)
        }
        guard let percent = UnitPriceMath.relativePercent(scannedPriceCents: a.priceCents!, scannedQuantity: firstQuantity,
                  alternativePriceCents: b.priceCents!, alternativeQuantity: secondQuantity) else {
            return result(.cannotCompare(reason: "Price or quantity is outside the supported range"))
        }
        let gap = PriceGap(packDifferenceCents: a.priceCents! - b.priceCents!, percent: percent,
            quantity: firstQuantity.count, unitName: unit, amount: firstQuantity)
        let verdict: Verdict = gap.packDifferenceCents > 0 ? .premium : (gap.packDifferenceCents < 0 ? .cheaper : .equal)
        return result(verdict, gap: gap)
    }

    /// Finds the exact photographed offer first. Never depends on network result order.
    public func match(product: ProductIdentity, offers: [Offer], suitability: [SuitabilityJudgment], now: Date) -> Comparison {
        let own = offers.filter { matchesScanned(product: product, offer: $0) }
        guard own.count == 1, let scanned = own.first else {
            return Comparison(product: product, scanned: nil, alternative: nil,
                              verdict: .cannotCompare(reason: own.isEmpty ? "The exact scanned variant was not verified" : "The scanned offer is ambiguous"))
        }
        return match(product: product, selection: OfferSelection(scanned: scanned, alternatives: offers.filter { $0.id != scanned.id }),
                     suitability: suitability, now: now)
    }

    public func match(product: ProductIdentity, selection: OfferSelection, suitability: [SuitabilityJudgment], now: Date) -> Comparison {
        chooseComparison(product: product, selection: selection, suitability: suitability, now: now, matcher: self)
    }

    public func suitabilityRequests(product: ProductIdentity, offers: [Offer], intendedUse: String) -> [SuitabilityRequest] {
        let own = offers.filter { matchesScanned(product: product, offer: $0) }
        guard own.count == 1, let scanned = own.first else { return [] }
        return suitabilityRequests(product: product, selection: OfferSelection(scanned: scanned, alternatives: offers.filter { $0.id != scanned.id }), intendedUse: intendedUse)
    }

    public func suitabilityRequests(product: ProductIdentity, selection: OfferSelection, intendedUse: String) -> [SuitabilityRequest] {
        guard let scanned = selection.scanned, !intendedUse.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        return selection.alternatives.filter { eligibilityIssue(product: product, scanned: scanned, alternative: $0) == nil && kitQuantityVerdict(scanned: scanned, alternative: $0) == nil }
            .sorted { $0.id < $1.id }
            .map { SuitabilityRequest(intendedUse: intendedUse, scanned: scanned, alternative: $0) }
    }

    private func eligibilityIssue(product: ProductIdentity, scanned a: Offer, alternative b: Offer) -> String? {
        if let reason = offerIssue(a) { return "Scanned offer: " + reason }
        if let reason = offerIssue(b) { return "Alternative offer: " + reason }
        guard let quantity = product.resolvedQuantity else { return "Pack count or size unreadable: take a close-up or choose the exact pack" }
        guard quantity == a.quantity else { return "Photo and selected listing pack counts conflict; take a close-up or choose the exact pack" }
        guard scannedRelationMatches(product: product, offer: a) else { return "Offer does not match the exact scanned variant" }
        guard a.isSale == b.isSale else { return "Sale and regular prices cannot be compared as the same offer terms" }
        guard normalized(a.retailer) == normalized(b.retailer), a.context.seller == b.context.seller,
              a.context.fulfilment == b.context.fulfilment, a.context.terms == b.context.terms else { return "Retailer, seller, fulfilment or offer terms differ" }
        guard a.sku != b.sku || a.sku == nil else { return "A different selected SKU is required" }
        guard a.url != b.url || a.evidence.selectedVariant != b.evidence.selectedVariant else { return "A different selected product is required" }
        guard a.evidence.marketedTo != b.evidence.marketedTo else { return "No supported audience contrast" }
        guard a.quantity?.kind == b.quantity?.kind else { return "Count, net-weight oz and fluid-volume fl oz cannot be equated" }
        if a.quantity?.kind == .count {
            guard normalized(a.evidence.unitName) == normalized(b.evidence.unitName) else { return "Normalized count units differ" }
        }
        guard formatsAreComparable(a, b) else { return "Product categories or incompatible razor formats differ" }
        if a.evidence.marketedTo == .unmarked || b.evidence.marketedTo == .unmarked {
            guard brandFamily(a) == brandFamily(b) else { return "Gendered and unmarked lines require the same brand family" }
        }
        return nil
    }

    private func offerIssue(_ offer: Offer) -> String? {
        guard let price = offer.priceCents, price > 0, offer.currency == "USD" else { return "A positive USD price is required" }
        guard let quantity = offer.quantity, offer.evidence.quantityVerified,
              quantity.kind != .count || !normalized(offer.evidence.unitName).isEmpty else { return "Selected pack quantity and unit are unverified" }
        guard offer.availability.isAvailable else { return "Online listing availability is unverified or unavailable" }
        guard comparisonFormat(offer) != nil else { return "Razor format is unknown; identify disposable, cartridge or starter kit" }
        guard !normalized(offer.retailer).isEmpty, !normalized(offer.context.seller).isEmpty,
              !normalized(offer.context.fulfilment).isEmpty, !normalized(offer.context.terms).isEmpty else { return "Offer conditions are unresolved" }
        guard offer.context.sellerBasis != .unresolved else { return "Seller is unresolved" }
        let shipping = offer.context.fulfilment.lowercased().contains("shipping")
        if isWalgreensPage(offer), shipping, !hasWalgreensShippingEvidence(offer) {
            return "Walgreens shipping needs its own online-price quote and positive arrival quote"
        }
        if offer.context.sellerBasis == .inferred {
            let pickup = offer.context.fulfilment.lowercased().contains("pickup")
                && !(offer.context.store ?? "").isEmpty && offer.context.sellerEvidence?.isPresent == true
                && offer.context.sellerEvidence?.source == offer.evidence.source
            guard normalized(offer.context.seller) == normalized(offer.retailer), pickup || hasWalgreensShippingEvidence(offer) else {
                return "Inferred seller needs positive retailer pickup or verified Walgreens shipping evidence"
            }
        }
        guard !normalized(offer.evidence.brand).isEmpty, !normalized(offer.evidence.selectedVariant).isEmpty,
              offer.evidence.variantVerified, !offer.evidence.source.isEmpty else { return "Brand or selected variant evidence is missing" }
        if isStarterKit(offer), KitContents(offer) == nil { return "Starter-kit contents need selected-page handle, cartridge and blade evidence" }
        guard supportsOfferAudience(offer) else { return "Audience needs attributed listing or label text" }
        return nil
    }

    private func matchesScanned(product: ProductIdentity, offer: Offer) -> Bool {
        scannedRelationMatches(product: product, offer: offer)
            && !normalized(product.brand).isEmpty && normalized(product.brand) == normalized(offer.evidence.brand)
            && !normalized(product.variant).isEmpty && normalized(product.variant) == normalized(offer.evidence.selectedVariant)
    }

    private func scannedRelationMatches(product: ProductIdentity, offer: Offer) -> Bool {
        if AudienceLexicon.classify(product.audienceEvidence?.quote ?? "") == .both { return false }
        guard let quantity = product.resolvedQuantity, quantity == offer.quantity else { return false }
        if quantity.kind == .count {
            guard !normalized(product.unitName).isEmpty, normalized(product.unitName) == normalized(offer.evidence.unitName) else { return false }
        }
        let quoted = [Audience.women, .men, .unmarked].filter { supportsAudience($0, evidence: product.audienceEvidence) }
        return quoted.isEmpty || (quoted.count == 1 && quoted.first == offer.evidence.marketedTo)
    }

    private func supportsOfferAudience(_ offer: Offer) -> Bool {
        let title = AudienceLexicon.classify(offer.title + "\n" + offer.evidence.details)
        if offer.evidence.marketedTo != .unmarked {
            guard supportsAudience(offer.evidence.marketedTo, evidence: offer.evidence.audienceEvidence) else { return false }
            if title == .both || title == .unisex { return false }
            if offer.evidence.marketedTo == .women && title == .men { return false }
            if offer.evidence.marketedTo == .men && title == .women { return false }
            return true
        }
        guard let evidence = offer.evidence.audienceEvidence, evidence.isPresent,
              evidence.source == offer.evidence.source,
              canonicalStore(offer.title).contains(canonicalStore(evidence.quote)) else { return false }
        return title == .unspecified || title == .unisex
    }

    private func suitabilityIssue(_ judgment: SuitabilityJudgment?, scanned: Offer, alternative: Offer) -> String? {
        guard let judgment else { return "Suitability for the stated use has not been judged" }
        guard judgment.scannedKey == scanned.suitabilityKey, judgment.alternativeKey == alternative.suitabilityKey else {
            return "Suitability judgment does not match the selected products and evidence"
        }
        guard judgment.status != .insufficient, !judgment.statedUse.isEmpty, !judgment.reason.isEmpty,
              !judgment.sharedFeatures.isEmpty else { return "Insufficient suitability evidence: " + judgment.reason }
        let sources = Set(judgment.evidence.filter(\.isPresent).map(\.source))
        guard sources.contains(scanned.evidence.source), sources.contains(alternative.evidence.source) else {
            return "Suitability judgment needs evidence from both listings"
        }
        if judgment.status == .comparable && !judgment.conditions.isEmpty { return "Suitability conditions are unresolved" }
        return nil
    }

    private func supportsAudience(_ audience: Audience, evidence: Evidence?) -> Bool {
        guard let evidence, evidence.isPresent else { return false }
        let found = AudienceLexicon.classify(evidence.quote)
        switch audience {
        case .women: return found == .women
        case .men: return found == .men
        case .unmarked: return found == .unisex
        case .unknown: return false
        }
    }

    private func normalized(_ value: String?) -> String {
        (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

extension Comparison {
    /// The single authority for outline styling and savings. Re-evaluate at foreground, card open and action time.
    public func presentation(at now: Date) -> ComparisonPresentation {
        switch FreshnessPolicy.freshness(of: self, at: now) {
        case .unknown: return .unresolved
        case .historical: return .historical
        case .saved: return .saved
        case .fresh: break
        }
        let checked = DeterministicTwinMatcher().compare(product: product, scanned: scanned, alternative: alternative, suitability: suitability, now: now)
        guard verdict == checked.verdict, unitGap == checked.unitGap, unitPrices == checked.unitPrices else { return .unresolved }
        if checked.unitGap != nil { return .conditionalUnitGap }
        if checked.unitPrices != nil { return .conditionalUnitPrices }
        if checked.gap != nil, checked.contextWarning != nil { return .conditionalGap }
        switch checked.verdict {
        case .premium: return .verifiedPremium
        case .equal: return .equal
        case .cheaper: return .cheaper
        case .inconclusive, .cannotCompare: return .unresolved
        }
    }

    public func canSave(at now: Date) -> Bool { presentation(at: now) == .verifiedPremium }
}

extension Comparison {
    public var differentStores: Bool {
        guard let a = scanned?.context, let b = alternative?.context else { return false }
        let first = canonicalStore(a.store)
        let second = canonicalStore(b.store)
        if a.fulfilment.lowercased().contains("pickup") && (first.isEmpty || second.isEmpty) { return true }
        return first != second
    }

    /// Non-nil means an informational observation: do not render it as a verified premium or enable saving.
    public var contextWarning: String? {
        guard let a = scanned?.context, let b = alternative?.context else { return "Offer context is missing" }
        if differentStores {
            return "Website prices for \(a.store ?? "unknown store") and \(b.store ?? "unknown store"); no same-store saving verified"
        }
        if a.fulfilment.lowercased().contains("shipping") {
            guard let market = a.market, !market.isEmpty, market == b.market else { return "Shipping destination or market is unverified" }
        } else if !a.fulfilment.lowercased().contains("pickup") { return "Fulfilment context is unverified" }
        return nil
    }
}

func chooseComparison(product: ProductIdentity, selection: OfferSelection, suitability: [SuitabilityJudgment], now: Date, matcher: any TwinMatcher) -> Comparison {
    guard let scanned = selection.scanned else { return matcher.compare(product: product, scanned: nil, alternative: nil, suitability: nil, now: now) }
    let comparisons = selection.alternatives.sorted { $0.id < $1.id }.map { candidate in
        matcher.compare(product: product, scanned: scanned, alternative: candidate,
                suitability: suitability.first { $0.scannedKey == scanned.suitabilityKey && $0.alternativeKey == candidate.suitabilityKey }, now: now)
    }
    let eligible = comparisons.filter { $0.gap != nil }
    if let best = eligible.min(by: { ($0.alternative?.priceCents ?? Int.max) < ($1.alternative?.priceCents ?? Int.max) }) { return best }
    let units = comparisons.filter { $0.unitGap != nil }
    if let observation = units.min(by: unitObservationPrecedes) { return observation }
    let conditional = comparisons.filter { $0.unitPrices != nil }
    if let pair = conditional.min(by: unitObservationPrecedes) { return pair }
    if let conditionalOrBulk = comparisons.first(where: { if case .inconclusive = $0.verdict { return true }; return false }) { return conditionalOrBulk }
    return comparisons.first ?? matcher.compare(product: product, scanned: scanned, alternative: nil, suitability: nil, now: now)
}

func unitObservationPrecedes(_ a: Comparison, _ b: Comparison) -> Bool {
    let aConditional = a.suitability?.status == .conditional
    let bConditional = b.suitability?.status == .conditional
    if aConditional != bConditional { return !aConditional }
    let firstPair = a.unitPrices ?? a.unitGap.flatMap { UnitPricePair(scanned: $0.scanned, alternative: $0.alternative, unitName: $0.unitName) }
    let secondPair = b.unitPrices ?? b.unitGap.flatMap { UnitPricePair(scanned: $0.scanned, alternative: $0.alternative, unitName: $0.unitName) }
    guard let first = firstPair, let second = secondPair else { return a.id < b.id }
    let firstDistance = abs(first.scanned.amount.amount - first.alternative.amount.amount)
    let secondDistance = abs(second.scanned.amount.amount - second.alternative.amount.amount)
    if firstDistance != secondDistance { return firstDistance < secondDistance }
    if first.alternative.costsLess(than: second.alternative) { return true }
    if second.alternative.costsLess(than: first.alternative) { return false }
    return a.id < b.id
}
