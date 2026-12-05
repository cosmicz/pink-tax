import Foundation

func isWalgreensPage(_ offer: Offer) -> Bool {
    guard offer.url.scheme == "https", let host = offer.url.host?.lowercased() else { return false }
    return host == "walgreens.com" || host.hasSuffix(".walgreens.com")
}

func hasWalgreensShippingEvidence(_ offer: Offer) -> Bool {
    guard isWalgreensPage(offer), offer.context.fulfilment.lowercased().contains("shipping"),
          let market = offer.context.market, !market.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
          let price = offer.priceEvidence, price.isPresent, price.source == offer.evidence.source,
          canonicalStore(price.quote).contains("when ordered online"),
          let shipping = offer.context.sellerEvidence, shipping.isPresent, shipping.source == offer.evidence.source else { return false }
    let lines = shipping.quote.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    guard let index = lines.firstIndex(where: { $0.caseInsensitiveCompare("Shipping") == .orderedSame }), index + 1 < lines.count else { return false }
    let line = lines[index + 1]
    let pattern = #"^Arrives\s+in\s+([1-9][0-9]*)(?:\s*[-–]\s*([1-9][0-9]*))?\s+days?\.?$"#
    guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
          let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
          let first = Range(match.range(at: 1), in: line), let start = Int(line[first]) else { return false }
    if match.range(at: 2).location == NSNotFound { return true }
    guard let second = Range(match.range(at: 2), in: line), let end = Int(line[second]) else { return false }
    return end >= start
}
