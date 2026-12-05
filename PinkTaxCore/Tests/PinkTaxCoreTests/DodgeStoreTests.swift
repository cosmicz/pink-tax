import Foundation
import Testing
@testable import PinkTaxCore

func temporaryStoreURL() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("pink26-\(UUID().uuidString)").appendingPathComponent("dodges.json")
}

@Test func saveTransformsTheLedgerAndSurvivesRelaunch() async throws {
    let url = temporaryStoreURL()
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    let store = try FileDodgeStore(fileURL: url)
    #expect(try await store.items().isEmpty)
    let comparison = syntheticComparison()
    let result = try await store.save(comparison, at: checked)
    guard case .saved(let entry) = result else { Issue.record("Expected a real save"); return }
    #expect(entry.potentialSavingsCents == 550)
    #expect(entry.comparison.gap?.quantity == 7)
    #expect(try await store.totalPotentialSavingsCents() == 550)
    let reopened = try FileDodgeStore(fileURL: url)
    #expect(try await reopened.items() == [entry])
    #expect(try await reopened.totalPotentialSavingsCents() == 550)
}

@Test func repeatedPairIgnoresPhotoIDURLSpellingAndPriceChanges() async throws {
    let url = temporaryStoreURL()
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    let store = try FileDodgeStore(fileURL: url)
    let original = syntheticComparison()
    _ = try await store.save(original, at: checked)
    let a = try #require(original.scanned), b = try #require(original.alternative)
    func changedURL(_ offer: Offer, price: Int) -> Offer {
        Offer(title: offer.title, retailer: offer.retailer, sku: offer.sku, url: URL(string: offer.url.absoluteString + "?utm_source=again")!,
              priceCents: price, currency: offer.currency, unitCount: offer.unitCount, availability: offer.availability,
              context: offer.context, observedAt: checked, evidence: offer.evidence)
    }
    let newProduct = ProductIdentity(id: "another-photo", brand: "FixtureCo", name: "Synthetic", variant: "Sensitive", unitCount: 7,
        unitName: "razor", marketedTo: .women, audienceEvidence: sampleProduct().audienceEvidence)
    let next = ReviewedMatcher().compare(product: newProduct, scanned: changedURL(a, price: 1799), alternative: changedURL(b, price: 1149), now: checked)
    let result = try await store.save(next, at: checked)
    guard case .alreadySaved(let saved) = result else { Issue.record("Same selected pair counted twice"); return }
    #expect(saved.potentialSavingsCents == 550)
    #expect(try await store.items().count == 1)
    #expect(try await store.totalPotentialSavingsCents() == 550)
}

@Test func everyNonPremiumAndStaleActionPreservesExistingHistory() async throws {
    let store = FakeDodgeStore()
    let premium = syntheticComparison()
    _ = try await store.save(premium, at: checked)
    let before = try await store.items()
    #expect(before.count == 1)
    let a = sampleOffer(), b = sampleOffer(price: 1149, audience: .men, audienceQuote: "men's")
    let invalidVerdicts: [Verdict] = [.equal, .cheaper, .inconclusive(reason: "test"), .cannotCompare(reason: "test")]
    for verdict in invalidVerdicts {
        let input = Comparison(product: sampleProduct(), scanned: a, alternative: b, verdict: verdict, suitability: sampleJudgment(a, b))
        let result = try await store.save(input, at: checked)
        guard case .rejected = result else { Issue.record("Non-premium mutated history"); continue }
        #expect(try await store.items() == before)
    }
    let expired = try await store.save(premium, at: checked.addingTimeInterval(900))
    guard case .rejected = expired else { Issue.record("Stale action must be rejected"); return }
    #expect(try await store.items() == before)
    #expect(try await store.totalPotentialSavingsCents() == 550)
}

@Test func forgedPremiumAndGapCannotCreateMoney() async throws {
    let store = FakeDodgeStore()
    let a = sampleOffer(price: 1149), b = sampleOffer(price: 1699, audience: .men, audienceQuote: "men's")
    let forged = Comparison(product: sampleProduct(), scanned: a, alternative: b, verdict: .premium,
        gap: PriceGap(packDifferenceCents: 1_000_000, percent: 900, quantity: 7, unitName: "razor"), suitability: sampleJudgment(a, b))
    #expect(!forged.canSave(at: checked))
    let result = try await store.save(forged, at: checked)
    guard case .rejected = result else { Issue.record("Trusted a forged verdict"); return }
    #expect(try await store.items().isEmpty)
    let actual = syntheticComparison()
    let wrongAmount = Comparison(product: actual.product, scanned: actual.scanned, alternative: actual.alternative, verdict: .premium,
        gap: PriceGap(packDifferenceCents: 1_000_000, percent: 900, quantity: 7, unitName: "razor"), suitability: actual.suitability)
    let saved = try await store.save(wrongAmount, at: checked)
    guard case .saved(let entry) = saved else { Issue.record("Expected recalculated valid premium"); return }
    #expect(entry.potentialSavingsCents == 550)
    #expect(entry.comparison.gap?.packDifferenceCents == 550)
}

@Test func corruptedHistoryIsReportedAndPreserved() async throws {
    let url = temporaryStoreURL()
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let data = Data("not JSON".utf8)
    try data.write(to: url)
    #expect(throws: (any Error).self) { try FileDodgeStore(fileURL: url) }
    #expect(try Data(contentsOf: url) == data)
}

@Test func failedPersistenceDoesNotChangeInMemoryLedger() async throws {
    let url = temporaryStoreURL()
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    let store = try FileDodgeStore(fileURL: url)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    await #expect(throws: (any Error).self) { try await store.save(syntheticComparison(), at: checked) }
    #expect(try await store.items().isEmpty)
}

@Test func actionClockRollbackCannotReenableAnExpiredComparison() async throws {
    let url = temporaryStoreURL()
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    let store = try FileDodgeStore(fileURL: url)
    let comparison = syntheticComparison()
    _ = try await store.save(comparison, at: checked.addingTimeInterval(900))
    let reopened = try FileDodgeStore(fileURL: url)
    let rolledBack = try await reopened.save(comparison, at: checked.addingTimeInterval(800))
    guard case .rejected = rolledBack else { Issue.record("Clock rollback restored freshness"); return }
    #expect(try await reopened.items().isEmpty)
}

@Test func legacyHistoryMissingNewFieldsKeepsMoneyButCannotCreateNewSaving() async throws {
    let url = temporaryStoreURL()
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    let store = try FileDodgeStore(fileURL: url)
    _ = try await store.save(syntheticComparison(), at: checked)
    var document = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    var items = try #require(document["items"] as? [[String: Any]])
    var comparison = try #require(items[0]["comparison"] as? [String: Any])
    for role in ["scanned", "alternative"] {
        var offer = try #require(comparison[role] as? [String: Any])
        var evidence = try #require(offer["evidence"] as? [String: Any])
        evidence.removeValue(forKey: "details")
        offer["evidence"] = evidence
        var context = try #require(offer["context"] as? [String: Any])
        for field in ["sellerBasis", "sellerEvidence", "market"] { context.removeValue(forKey: field) }
        offer["context"] = context
        comparison[role] = offer
    }
    items[0]["comparison"] = comparison
    items[0]["id"] = "legacy identity representation"
    document["items"] = items
    try JSONSerialization.data(withJSONObject: document).write(to: url)
    let reopened = try FileDodgeStore(fileURL: url)
    let history = try await reopened.items()
    #expect(history.count == 1)
    #expect(try await reopened.totalPotentialSavingsCents() == 550)
    #expect(history.first?.comparison.scanned?.evidence.details == "")
    #expect(history.first?.comparison.canSave(at: checked) == false)
}

@Test func impossibleHistoricalMoneyIsRejectedWithoutOverwritingTheFile() async throws {
    let url = temporaryStoreURL()
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    let store = try FileDodgeStore(fileURL: url)
    _ = try await store.save(syntheticComparison(), at: checked)
    var document = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    var items = try #require(document["items"] as? [[String: Any]])
    items[0]["potentialSavingsCents"] = 1_000_000
    document["items"] = items
    let data = try JSONSerialization.data(withJSONObject: document)
    try data.write(to: url)
    #expect(throws: (any Error).self) { try FileDodgeStore(fileURL: url) }
    #expect(try Data(contentsOf: url) == data)
}

@Test(arguments: ["verdict", "duplicate"])
func historicalVerdictsAndDuplicatePairsCannotInflateTheLedger(mode: String) async throws {
    let url = temporaryStoreURL()
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    let store = try FileDodgeStore(fileURL: url)
    _ = try await store.save(syntheticComparison(), at: checked)
    var document = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    var items = try #require(document["items"] as? [[String: Any]])
    if mode == "duplicate" { items.append(items[0]) }
    else {
        var comparison = try #require(items[0]["comparison"] as? [String: Any])
        comparison["verdict"] = ["equal": [:]]
        items[0]["comparison"] = comparison
    }
    document["items"] = items
    let data = try JSONSerialization.data(withJSONObject: document)
    try data.write(to: url)
    #expect(throws: (any Error).self) { try FileDodgeStore(fileURL: url) }
    #expect(try Data(contentsOf: url) == data)
}
