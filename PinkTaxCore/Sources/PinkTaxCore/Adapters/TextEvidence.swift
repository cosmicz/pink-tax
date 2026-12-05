import Foundation

public struct QuotedValue<Value: Equatable & Sendable>: Equatable, Sendable {
    public let value: Value
    public let quote: String
}

public enum TextEvidence {
    public static func brandFamily(_ value: String?) -> String {
        let brand = (value ?? "").lowercased().components(separatedBy:CharacterSet.alphanumerics.inverted).joined()
        for family in ["gillette","schick","bic","dove","degree","oldspice"] where brand.hasPrefix(family) { return family }
        return brand.hasPrefix("venus") ? "gillette" : brand
    }

    static func printedCount(in text: String) -> QuotedValue<Int>? {
        if let count = packCount(in:text) { return count }
        let trimmed = text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard trimmed.range(of:#"^\d+$"#,options:.regularExpression) != nil, let value = Int(trimmed), value > 0 else { return nil }
        return QuotedValue(value:value,quote:trimmed)
    }
    public static func packCount(in text: String) -> QuotedValue<Int>? {
        for pattern in [#"(?<![\d.])\b(\d+)(?:\.0)?\s*(?:-\s*)?(?:ct|count|ea)\b(?:\s+pack)?"#,
                        #"(?<![\d.])\b(\d+)\s+(?:disposable\s+)?razors\b"#,
                        #"\bpack\s+of\s+(\d+)\b"#] {
            if let match = match(pattern, in: text), let count = Int(match.groups[0]), count > 0 {
                return QuotedValue(value: count, quote: match.quote)
            }
        }
        return nil
    }

    public static func blades(in text: String) -> QuotedValue<Int>? {
        guard let result = match(#"\b(twin|two|three|four|five|six|\d+)\s*[- ]\s*blades?d?\b(?!\s+(?:refills?|cartridges?))"#, in: text) else { return nil }
        let words = ["twin":2,"two":2,"three":3,"four":4,"five":5,"six":6]
        guard let value = Int(result.groups[0]) ?? words[result.groups[0].lowercased()], value > 0 else { return nil }
        return QuotedValue(value: value, quote: result.quote)
    }

    public static func audience(in text: String) -> QuotedValue<Audience>? {
        let women = match(#"\b(?:for\s+women|women(?:['’]?s)?|woman|female)\b"#, in: text)
        let men = match(#"\b(?:for\s+men|men(?:['’]?s)?|man|male)\b"#, in: text)
        if women == nil, men == nil, let unmarked = match(#"\b(?:unisex|all genders|gender neutral)\b"#,in:text) {
            return QuotedValue(value:.unmarked,quote:unmarked.quote)
        }
        guard (women == nil) != (men == nil) else { return nil }
        if let women { return QuotedValue(value: .women, quote: women.quote) }
        return men.map { QuotedValue(value: .men, quote: $0.quote) }
    }

    public static func format(in text: String) -> QuotedValue<String>? {
        // A refill listing can mention a disposable handle; leave ambiguous text unverified.
        let disposable = match(#"\bdisposable\b"#, in: text)
        let cartridge = match(#"\b(?:refills?|cartridges?)\b"#, in: text)
        guard (disposable == nil) != (cartridge == nil) else { return nil }
        if let disposable { return QuotedValue(value: "disposable", quote: disposable.quote) }
        return cartridge.map { QuotedValue(value: "cartridge", quote: $0.quote) }
    }

    public static func brand(in text: String) -> QuotedValue<String>? {
        guard let found = match(#"\b(dealworthy|up&up|gillette(?:\s+venus)?|schick|bic)\b"#, in: text) else { return nil }
        let known = ["dealworthy":"Dealworthy", "up&up":"up&up", "gillette":"Gillette", "gillette venus":"Gillette Venus", "schick":"Schick", "bic":"BIC"]
        return QuotedValue(value: known[found.quote.lowercased()] ?? found.quote, quote: found.quote)
    }

    public static func heading(in markdown: String) -> String? {
        match(#"(?m)^#\s+(.+)$"#, in: markdown)?.groups.first
    }

    public static func pageBrand(in markdown: String) -> QuotedValue<String>? {
        guard let found = match(#"\[Shop all\s+([^\]]+)\]\([^)]*\)"#,in:markdown), let value = found.groups.first else { return nil }
        return QuotedValue(value:value.trimmingCharacters(in:.whitespacesAndNewlines),quote:found.quote)
    }

    public static func leadingBrand(_ brand: String, in title: String) -> QuotedValue<String>? {
        let letters = brand.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
        guard !letters.isEmpty else { return nil }
        let pattern = #"^\s*"# + letters.map { NSRegularExpression.escapedPattern(for:String($0)) }.joined(separator:#"[\W_]*"#) + #"\b"#
        guard let found = match(pattern,in:title) else { return nil }
        return QuotedValue(value:found.quote.trimmingCharacters(in:.whitespacesAndNewlines),quote:found.quote)
    }

    public static func plainText(_ markdown: String) -> String {
        let linked = markdown.replacingOccurrences(of:#"\[([^\]]+)\]\([^)]*\)"#,with:"$1",options:.regularExpression)
        return linked.replacingOccurrences(of:#"[*_`\\]"#,with:"",options:.regularExpression)
            .replacingOccurrences(of:#"^\s*-\s*"#,with:"",options:.regularExpression).trimmingCharacters(in:.whitespacesAndNewlines)
    }

    public static func canonicalURL(_ url: URL) -> URL {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        parts.fragment = nil
        let tracking: Set<String> = ["criteria", "position", "wic", "showonlyquestions"]
        parts.queryItems = parts.queryItems?.filter { !tracking.contains($0.name.lowercased()) && !$0.name.lowercased().hasPrefix("utm_") }
        if parts.queryItems?.isEmpty == true { parts.queryItems = nil }
        return parts.url ?? url
    }

    public static func productPin(_ url: URL) -> String? {
        if let target = match(#"/-/A-(\d+)(?:/|$)"#, in: url.path) { return target.groups.first }
        return match(#"/ID=((?:prod)?\d+)-product(?:/|$)"#, in: url.path)?.groups.first
    }

    private static func match(_ pattern: String, in text: String) -> (quote: String, groups: [String])? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let result = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let full = Range(result.range, in: text) else { return nil }
        return (String(text[full]), (1..<result.numberOfRanges).compactMap { Range(result.range(at: $0), in: text).map { String(text[$0]) } })
    }
}
