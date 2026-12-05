import Foundation

public struct SalePriceEvidence: Equatable, Sendable {
    public let regularPriceCents: Int
    public let quote: String
}

extension TextEvidence {
    /// Only the selected Walgreens price block establishes a sale; carousel tiles are excluded.
    public static func sale(in markdown: String, priceCents: Int) -> SalePriceEvidence? {
        guard let heading = markdown.range(of:#"(?m)^#\s+.+$"#,options:.regularExpression),
              let end = markdown.range(of:"When ordered online",options:.caseInsensitive,range:heading.upperBound..<markdown.endIndex) else { return nil }
        let block = String(markdown[heading.upperBound..<end.lowerBound])
        let pattern = #"(?im)^\s*\$\s*(\d+(?:\.\d{1,2})?)\s*Old price[^\r\n]*$"#
        guard let regex = try? NSRegularExpression(pattern:pattern),
              let match = regex.firstMatch(in:block,range:NSRange(block.startIndex...,in:block)),
              let amount = Range(match.range(at:1),in:block), let full = Range(match.range,in:block),
              let dollars = Double(block[amount]), dollars.isFinite, dollars > 0, dollars * 100 < Double(Int.max) else { return nil }
        let cents = Int((dollars * 100).rounded())
        guard cents > priceCents, priceCents > 0 else { return nil }
        return SalePriceEvidence(regularPriceCents:cents,quote:String(block[full]).trimmingCharacters(in:.whitespacesAndNewlines))
    }
}
