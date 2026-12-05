import Foundation

public struct RazorKitContents: Equatable, Sendable {
    public let handles: QuotedValue<Int>
    public let cartridges: QuotedValue<Int>
}

extension TextEvidence {
    /// Compatibility text is not evidence that a handle is included in this sellable kit.
    public static func kitContents(in title: String, description: String, features: [String]) -> RazorKitContents? {
        let text = ([title,description] + features).flatMap { $0.components(separatedBy:".") }
            .filter { line in
                line.range(of:#"\b(?:compatible|works with|fits)\b"#, options:[.regularExpression,.caseInsensitive]) == nil
            }.joined(separator:"\n")
        let count = #"(a|an|one|two|three|four|five|six|\d+)"#
        let handlePatterns = [#"\b"# + count + #"\s+handles?\b"#,
            #"\b(?:with|includes?|contains?)\s+"# + count + #"\s+(?:[\p{L}-]+\s+){0,5}handles?\b"#]
        let handles = handlePatterns.flatMap { componentMatches($0,in:text) }
        let cartridgePattern = #"\b"# + count + #"\s+(?:razor\s+)?(?:blade\s+)?(?:[\p{L}\d]+-blade\s+)?(?:refills?|cartridges?)\b"#
        let cartridges = componentMatches(cartridgePattern,in:text)
        guard let handle = handles.first, let cartridge = cartridges.first,
              Set(handles.map(\.value)).count == 1, Set(cartridges.map(\.value)).count == 1 else { return nil }
        return RazorKitContents(handles:handle,cartridges:cartridge)
    }

    private static func componentMatches(_ pattern: String, in text: String) -> [QuotedValue<Int>] {
        guard let regex = try? NSRegularExpression(pattern:pattern,options:.caseInsensitive) else { return [] }
        let words = ["a":1,"an":1,"one":1,"two":2,"three":3,"four":4,"five":5,"six":6]
        return regex.matches(in:text,range:NSRange(text.startIndex...,in:text)).compactMap { match in
            guard let number = Range(match.range(at:1),in:text),let quote = Range(match.range,in:text),
                  let value = Int(text[number]) ?? words[text[number].lowercased()], value > 0 else { return nil }
            return QuotedValue(value:value,quote:String(text[quote]))
        }
    }
}
