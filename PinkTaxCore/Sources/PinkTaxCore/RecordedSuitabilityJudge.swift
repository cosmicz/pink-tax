import Foundation

/// Replays reviewed decisions only for the same evidence and shopper need. Unknown pairs fail closed.
public struct RecordedSuitabilityJudge: SuitabilityJudge {
    public let judgments: [SuitabilityJudgment]
    public init(judgments: [SuitabilityJudgment]) { self.judgments = judgments }
    public func judge(_ request: SuitabilityRequest) async throws -> SuitabilityJudgment {
        if let recorded = judgments.first(where: {
            $0.scannedKey == request.scanned.offerKey && $0.alternativeKey == request.alternative.offerKey
                && $0.statedUse.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    == request.intendedUse.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }) { return recorded }
        return SuitabilityJudgment(scannedKey: request.scanned.offerKey, alternativeKey: request.alternative.offerKey,
            status: .insufficient, statedUse: request.intendedUse, sharedFeatures: [], materialDifferences: [],
            reason: "No reviewed judgment for these products and this intended use", evidence: [])
    }
}
