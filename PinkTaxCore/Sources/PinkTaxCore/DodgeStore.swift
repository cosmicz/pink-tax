import Foundation

public enum DodgeStoreError: Error { case invalidHistory, unsupportedVersion, totalOverflow }

extension DodgeStore {
    public func totalPotentialSavingsCents() async throws -> Int {
        try sumSavings(await items())
    }
}

private func sumSavings(_ items: [DodgedItem]) throws -> Int {
    try items.reduce(0) { total, item in
        let result = total.addingReportingOverflow(item.potentialSavingsCents)
        guard !result.overflow, item.potentialSavingsCents > 0 else { throw DodgeStoreError.totalOverflow }
        return result.partialValue
    }
}

/// The only mutation of savings: revalidate the snapshot and insert one equal-quantity money amount.
struct DodgeLedger {
    private(set) var items: [DodgedItem]
    private(set) var clockHighWater: Date?

    init() { items = []; clockHighWater = nil }

    init(items: [DodgedItem], clockHighWater: Date? = nil) throws {
        var ids = Set<String>()
        var rawPairs = Set<String>()
        var indices: [String: Int] = [:]
        var migrated: [DodgedItem] = []
        for item in items {
            guard item.comparison.verdict == .premium, let a = item.comparison.scanned, let b = item.comparison.alternative,
                  a.currency == "USD", b.currency == "USD", let amount = a.quantity, amount == b.quantity,
                  let price = a.priceCents, let other = b.priceCents, price > 0, other > 0,
                  item.potentialSavingsCents > 0, price - other == item.potentialSavingsCents,
                  let id = Self.key(item.comparison), ids.insert(item.id).inserted else { throw DodgeStoreError.invalidHistory }
            let rawPair = stableKey([id, a.context.store ?? "", b.context.store ?? ""])
            guard rawPairs.insert(rawPair).inserted else { throw DodgeStoreError.invalidHistory }
            let entry = DodgedItem(id: id, comparison: item.comparison,
                potentialSavingsCents: item.potentialSavingsCents, savedAt: item.savedAt)
            if let index = indices[id] {
                // Formatting-only legacy duplicates represent one bookmark. Preserve the earliest snapshot.
                if entry.savedAt < migrated[index].savedAt { migrated[index] = entry }
            } else {
                indices[id] = migrated.count
                migrated.append(entry)
            }
        }
        _ = try sumSavings(migrated)
        self.items = migrated
        self.clockHighWater = ([clockHighWater].compactMap { $0 } + items.map(\.savedAt)).max()
    }

    mutating func save(_ comparison: Comparison, at now: Date) throws -> DodgeSaveResult {
        if let clockHighWater, now < clockHighWater { return .rejected(reason: "Device clock moved backward; refresh before saving") }
        clockHighWater = now
        guard let checked = Self.revalidated(comparison, at: now), let amount = checked.gap?.packDifferenceCents, let id = Self.key(checked) else {
            return .rejected(reason: "Only a current, verified premium for the same quantity can add potential savings")
        }
        if let existing = items.first(where: { $0.id == id }) { return .alreadySaved(existing) }
        let entry = DodgedItem(id: id, comparison: checked, potentialSavingsCents: amount, savedAt: now)
        let next = items + [entry]
        _ = try sumSavings(next)
        items = next
        return .saved(entry)
    }

    private static func revalidated(_ comparison: Comparison, at now: Date) -> Comparison? {
        guard let first = comparison.scanned?.quantity, let second = comparison.alternative?.quantity,
              first == second, comparison.canSave(at: now) else { return nil }
        return DeterministicTwinMatcher().compare(product: comparison.product, scanned: comparison.scanned,
            alternative: comparison.alternative, suitability: comparison.suitability, now: now)
    }

    private static func key(_ comparison: Comparison) -> String? {
        guard let scanned = comparison.scanned, let alternative = comparison.alternative else { return nil }
        return stableKey([scanned.identityKey, alternative.identityKey])
    }
}

/// Own one actor per file. Writes replace the JSON atomically before publishing the new ledger.
public actor FileDodgeStore: DodgeStore {
    private struct Snapshot: Codable {
        let version: Int
        let items: [DodgedItem]
        let clockHighWater: Date?
    }
    public let fileURL: URL
    private var ledger: DodgeLedger

    public init(fileURL: URL? = nil) throws {
        let destination: URL
        if let fileURL { destination = fileURL }
        else {
            destination = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                appropriateFor: nil, create: true).appendingPathComponent("PinkTax", isDirectory: true).appendingPathComponent("dodges.json")
        }
        self.fileURL = destination
        if FileManager.default.fileExists(atPath: destination.path) {
            let snapshot = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: destination))
            guard snapshot.version == 1 else { throw DodgeStoreError.unsupportedVersion }
            ledger = try DodgeLedger(items: snapshot.items, clockHighWater: snapshot.clockHighWater)
        } else { ledger = DodgeLedger() }
    }

    public func items() async throws -> [DodgedItem] { ledger.items }

    public func save(_ comparison: Comparison, at now: Date) async throws -> DodgeSaveResult {
        var candidate = ledger
        let result = try candidate.save(comparison, at: now)
        guard candidate.items != ledger.items || candidate.clockHighWater != ledger.clockHighWater else { return result }
        let data = try JSONEncoder().encode(Snapshot(version: 1, items: candidate.items, clockHighWater: candidate.clockHighWater))
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
        ledger = candidate
        return result
    }
}
