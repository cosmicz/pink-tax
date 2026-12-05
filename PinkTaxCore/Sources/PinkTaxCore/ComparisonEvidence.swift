import Foundation

func canonicalStore(_ value: String?) -> String {
    (value ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
}

struct KitContents {
    let handles: Int
    let cartridges: Int
    let blades: Int

    init?(_ offer: Offer) {
        guard let attributes = offer.evidence.specs?.attributes,
              let handles = Int(attributes["handles"] ?? ""), handles > 0,
              let cartridges = Int(attributes["cartridges"] ?? ""), cartridges > 0,
              let blades = Int(attributes["blades"] ?? ""), blades > 0,
              let quote = attributes["contentsQuote"], !quote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let text = canonicalStore(offer.title + "\n" + offer.evidence.details)
        let normalizedQuote = canonicalStore(quote)
        guard text.contains(normalizedQuote),
              normalizedQuote.range(of: #"\b(handles?|cartridges?|refills?)\b"#, options: .regularExpression) != nil,
              text.range(of: #"\bhandles?\b"#, options: .regularExpression) != nil,
              text.range(of: #"\b(cartridges?|refills?)\b"#, options: .regularExpression) != nil else { return nil }
        self.handles = handles; self.cartridges = cartridges; self.blades = blades
    }

    func hasSameQuantity(as other: KitContents) -> Bool {
        // Blades per head are a functional spec. The suitability model judges that difference.
        handles == other.handles && cartridges == other.cartridges
    }
}

func isStarterKit(_ offer: Offer) -> Bool {
    let unit = canonicalStore(offer.evidence.unitName)
    return ["kit", "starter kit", "starter kits", "razor kit"].contains(unit)
        || canonicalStore(offer.evidence.specs?.format).contains("kit")
}

func kitQuantityVerdict(scanned: Offer, alternative: Offer) -> Verdict? {
    guard isStarterKit(scanned) || isStarterKit(alternative) else { return nil }
    guard isStarterKit(scanned), isStarterKit(alternative), let a = KitContents(scanned), let b = KitContents(alternative) else {
        return .cannotCompare(reason: "Starter-kit contents need selected-page handle, cartridge and blade evidence")
    }
    guard a.hasSameQuantity(as: b) else { return .inconclusive(reason: "Starter kits contain different handle or cartridge quantities") }
    return nil
}

func comparisonFormat(_ offer: Offer) -> String? {
    guard let specs = offer.evidence.specs else { return nil }
    let format = canonicalStore(specs.format).replacingOccurrences(of: " ", with: "")
    let category = canonicalStore(specs.category)
    guard !category.isEmpty, !format.isEmpty, format != "unknown" else { return nil }
    if category.contains("razor") || ["disposable", "cartridge", "starterkit"].contains(format) {
        return ["disposable", "cartridge", "starterkit"].contains(format) ? format : nil
    }
    return format
}

func formatsAreComparable(_ a: Offer, _ b: Offer) -> Bool {
    guard let first = comparisonFormat(a), let second = comparisonFormat(b) else { return false }
    let razor = ["disposable", "cartridge", "starterkit"]
    if razor.contains(first) || razor.contains(second) { return first == second }
    return canonicalStore(a.evidence.specs?.category) == canonicalStore(b.evidence.specs?.category)
}
func brandFamily(_ offer: Offer) -> String {
    canonicalStore(offer.evidence.brandFamily ?? offer.evidence.brand).filter { $0.isLetter || $0.isNumber }
}
func quantityUnitName(_ quantity: Quantity, countName: String?) -> String {
    switch quantity.kind {
    case .count: return canonicalStore(countName).isEmpty ? "item" : countName!
    case .oz: return "oz"
    case .flOz: return "fl oz"
    }
}
func unitObservationAllowed(_ offer: Offer) -> Bool {
    guard let quantity = offer.quantity else { return false }
    if quantity.kind != .count { return true }
    let format = comparisonFormat(offer)
    if ["cartridge", "starterkit"].contains(format ?? "") { return false }
    return true
}
