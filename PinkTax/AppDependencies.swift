import Foundation
import PinkTaxCore

@MainActor
enum AppDependencies {
    static func configured() -> ShelfSession {
        let info = Bundle.main.infoDictionary?.compactMapValues { $0 as? String } ?? [:]
        guard info["PINKTAX_ENABLE_LIVE"] == "YES" else { return rehearsal() }
        let keys = APIKeys(info: info)
        let client = ContextDevClient(apiKey: keys.contextDev)
        let directory = OfferCacheStore.applicationSupportURL.deletingLastPathComponent()
        let walgreens = OfferCacheStore(fileURL: directory.appendingPathComponent("walgreens-offers.json"))
        let target = OfferCacheStore(fileURL: directory.appendingPathComponent("target-offers.json"))
        let connectivity = NetworkStatus.shared.snapshot
        let finder = RetailerRoutingFinder(choice: RetailerChoice.shared.snapshot,
            walgreens: CachingOfferFinder(inner: ContextDevOfferFinder(client: client, retailer: .walgreens, cache: walgreens), store: walgreens, isOnline: { connectivity.isOnline }),
            target: CachingOfferFinder(inner: ContextDevOfferFinder(client: client, retailer: .target, cache: target), store: target, isOnline: { connectivity.isOnline }))
        let seed = Bundle.main.url(forResource: "DebugSeedPages", withExtension: "jsonl")
        return ShelfSession(identifier: OpenAIVisionIdentifier(apiKey: keys.openAI), finder: finder,
            matcher: DeterministicTwinMatcher(), judge: OpenAISuitabilityJudge(apiKey: keys.openAI, model: "gpt-4.1-2025-04-14"),
            store: persistentStore(name: "dodges.json"), isRehearsal: false,
            prepare: {
                if let seed, let data = try? Data(contentsOf: seed) {
                    _ = try? await walgreens.mergeSeedPages(data: data, now: Date())
                }
            }, isOnline: { connectivity.isOnline })
    }

    static func rehearsal(storeURL: URL? = nil, clock: @escaping @Sendable () -> Date = { Date() }) -> ShelfSession {
        ShelfSession(identifier: FakeProductIdentifier(products: RehearsalCatalog.products),
            finder: RehearsalOfferFinder(clock: clock), matcher: DeterministicTwinMatcher(),
            judge: RecordedSuitabilityJudge(judgments: [ReviewedKitFixture.judgment]),
            store: persistentStore(name: "rehearsal-dodges.json", url: storeURL), isRehearsal: true,
            clock: clock, defaultUse: ReviewedKitFixture.intendedUse)
    }

    private static func persistentStore(name: String, url: URL? = nil) -> any DodgeStore {
        do {
            let destination = url ?? URL.applicationSupportDirectory.appendingPathComponent("PinkTax", isDirectory: true).appendingPathComponent(name)
            return try FileDodgeStore(fileURL: destination)
        } catch { return UnavailableDodgeStore() }
    }
}

private struct UnavailableDodgeStore: DodgeStore {
    struct ReadError: LocalizedError { var errorDescription: String? { "The saved list is unavailable. Existing data has not been replaced." } }
    func items() async throws -> [DodgedItem] { throw ReadError() }
    func save(_ comparison: Comparison, at now: Date) async throws -> DodgeSaveResult {
        .rejected(reason: "Saving is unavailable. Existing data has not been replaced.")
    }
}
