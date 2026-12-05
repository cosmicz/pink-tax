import Foundation

public enum AudienceTextKind: String, Sendable { case women, men, both, unisex, unspecified }

/// Shared by label and selected-listing parsers. Whole words prevent "women" from also matching "men".
public enum AudienceLexicon {
    public static func classify(_ text: String) -> AudienceTextKind {
        let women = contains(#"\b(?:wom[ae]n(?:['’]?s)?|lad(?:y|ies)|females?)\b"#, in: text)
        let men = contains(#"\b(?:m[ae]n(?:['’]?s)?|males?)\b"#, in: text)
        if women && men { return .both }
        if contains(#"\b(?:unisex|all genders|gender[- ]neutral|unmarked)\b"#, in: text) { return .unisex }
        if women { return .women }
        if men { return .men }
        return .unspecified
    }
    private static func contains(_ pattern: String, in text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
}
