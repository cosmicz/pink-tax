import Foundation

struct ShippingPriceEvidence: Sendable {
    let priceQuote: String
    let shippingQuote: String
}

extension TextEvidence {
    static func shipping(in markdown: String, priceCents: Int) -> ShippingPriceEvidence? {
        guard let heading = markdown.range(of:#"(?m)^#\s+.+$"#,options:.regularExpression) else { return nil }
        var own = String(markdown[heading.lowerBound...])
        for marker in ["## Similar","## Frequently Bought Together","## Related","## Customers also"] {
            if let end = own.range(of:marker,options:.caseInsensitive) { own = String(own[..<end.lowerBound]) }
        }
        guard let online = own.range(of:#"(?im)^\s*When ordered online\s*$"#,options:.regularExpression),
              let fulfillment = own.range(of:"Fulfillment Delivery Options",options:.caseInsensitive), online.lowerBound < fulfillment.lowerBound else { return nil }
        let prices = String(own[..<online.lowerBound])
        guard let priceRegex = try? NSRegularExpression(pattern:#"(?m)^[ \t]*\$\s*(\d+(?:\.\d{1,2})?)[^\r\n]*$"#) else { return nil }
        let matches = priceRegex.matches(in:prices,range:NSRange(prices.startIndex...,in:prices)).filter { match in
            guard let amount = Range(match.range(at:1),in:prices),let line = Range(match.range,in:prices),
                  let dollars = Double(prices[amount]), dollars.isFinite, dollars > 0, dollars * 100 < Double(Int.max),
                  !prices[line].localizedCaseInsensitiveContains("Old price") else { return false }
            return Int((dollars * 100).rounded()) == priceCents
        }
        guard matches.count == 1, let priceRange = Range(matches[0].range,in:prices) else { return nil }
        var priceStart = own.index(own.startIndex,offsetBy:prices.distance(from:prices.startIndex,to:priceRange.lowerBound))
        if let sale = sale(in:own,priceCents:priceCents),let old = own.range(of:sale.quote),old.lowerBound < priceStart {
            priceStart = old.lowerBound
        }
        let fulfillmentBlock = String(own[fulfillment.upperBound...])
        if fulfillmentBlock.range(of:#"(?im)^\s*Shipping\s+(?:Out of stock|Not available)\b"#,options:.regularExpression) != nil { return nil }
        let pattern = #"(?im)^[ \t]*Shipping[ \t]*\r?\n\s*Arrives in (\d+)(?:[-–](\d+))? days?[^\r\n]*$"#
        guard let regex = try? NSRegularExpression(pattern:pattern),
              let arrival = regex.firstMatch(in:fulfillmentBlock,range:NSRange(fulfillmentBlock.startIndex...,in:fulfillmentBlock)),
              let first = Range(arrival.range(at:1),in:fulfillmentBlock),let minimum = Int(fulfillmentBlock[first]),minimum > 0,
              let quote = Range(arrival.range,in:fulfillmentBlock) else { return nil }
        if let last = Range(arrival.range(at:2),in:fulfillmentBlock),let maximum = Int(fulfillmentBlock[last]),maximum < minimum { return nil }
        return ShippingPriceEvidence(priceQuote:String(own[priceStart..<online.upperBound]).trimmingCharacters(in:.whitespacesAndNewlines),
            shippingQuote:String(fulfillmentBlock[quote]).trimmingCharacters(in:.whitespacesAndNewlines))
    }
}
