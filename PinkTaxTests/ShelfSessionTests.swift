import PinkTaxCore
import UIKit
import XCTest
@testable import PinkTax

@MainActor
final class ShelfSessionTests: XCTestCase {
    func testResetRejectsLateIdentification() async throws {
        let identifier = HeldIdentifier()
        let session = ShelfSession(identifier: identifier)
        session.scanSample()
        await settle { await identifier.isWaiting }
        session.reset()
        await identifier.resume()
        for _ in 0..<20 { await Task.yield() }
        XCTAssertNil(session.photo)
        XCTAssertTrue(session.slots.isEmpty)
        XCTAssertFalse(session.identifying)
    }

    func testPendingTapPrioritizesAndTerminalTapOpensReason() async throws {
        let finder = ControlledFinder()
        let session = ShelfSession(finder: finder, maxConcurrentLookups: 1)
        session.scanSample()
        await settle { finder.requested.count == 1 }
        let products = FixtureCatalog.products
        session.select(products[2].id)
        XCTAssertNil(session.selectedProductID)
        finder.finish(products[0].id)
        await settle { finder.requested.count == 2 }
        XCTAssertEqual(finder.requested[1], products[2].id)
        finder.finish(products[2].id)
        await settle { session.slots.first { $0.id == products[2].id }?.phase == .completed }
        session.select(products[2].id)
        XCTAssertEqual(session.selectedProductID, products[2].id)
        XCTAssertNotNil(session.selectedSlot?.comparison)
        session.reset()
        finder.finishAll()
    }

    func testRefreshUpdatesAlreadyVisibleSlot() async throws {
        let finder = ControlledFinder()
        let session = ShelfSession(finder: finder, maxConcurrentLookups: 1)
        session.scanSample()
        await settle { finder.requested.count == 1 }
        let product = FixtureCatalog.products[0]
        let old = FixtureCatalog.offers(for: product, observedAt: Date().addingTimeInterval(-1800))
        finder.emit(product.id, update: OfferLookupUpdate(phase: .refreshing, offers: old, freshness: .saved))
        await settle { session.slots.first?.comparison != nil }
        session.select(product.id)
        XCTAssertEqual(FreshnessPolicy.freshness(of: session.selectedSlot!.comparison!, at: session.now), .saved)
        let fresh = FixtureCatalog.offers(for: product, observedAt: Date())
        finder.emit(product.id, update: OfferLookupUpdate(phase: .completed, offers: fresh, freshness: .fresh))
        await settle { session.selectedSlot?.freshness == .fresh }
        XCTAssertEqual(FreshnessPolicy.freshness(of: session.selectedSlot!.comparison!, at: session.now), .fresh)
        session.reset()
        finder.finishAll()
    }

    func testManualObservationSurvivesLateSuitability() async {
        let judge = HeldJudge()
        let session = ShelfSession(judge: judge, maxConcurrentLookups: 1)
        session.scanSample()
        await settle { await judge.calls == 1 }
        session.select(FixtureCatalog.products[0].id)
        await session.recordManualPrice(cents: 900, sku: "confirmed-shelf", retailer: "Example Store", store: "Mission St")
        await judge.release()
        await settle { await judge.calls >= 2 }
        XCTAssertEqual(session.selectedSlot?.comparison?.scanned?.priceCents, 900)
        XCTAssertEqual(session.selectedSlot?.comparison?.scanned?.source, .manual)
        XCTAssertEqual(session.selectedSlot?.comparison?.scanned?.context.store, "Mission St")
        session.reset()
        await judge.release()
    }

    func testUnreadablePhotoShowsRecoveryWithoutRawDiagnostic() async {
        let session = ShelfSession(identifier: FaultIdentifier())
        session.scanSample()
        await settle { !session.identifying && session.message != nil }
        XCTAssertEqual(session.message, "Labels could not be read. Move closer to the brand and pack count, then retry.")
        XCTAssertFalse(session.message?.contains("InternalDebugFailure") ?? true)
        #if DEBUG
        XCTAssertTrue(session.debugDiagnostic?.contains("InternalDebugFailure") ?? false)
        #endif
        session.reset()
    }

    func testForegroundRefreshCoalescesAndUpdatesVisibleComparison() async {
        let clock = HeldClock(Date())
        let finder = ControlledFinder()
        let product = FixtureCatalog.products[0]
        let session = ShelfSession(identifier: FakeProductIdentifier(products: [product]), finder: finder, clock: { clock.now })
        session.scanSample()
        await settle { finder.requested.count == 1 }
        finder.emit(product.id, update: OfferLookupUpdate(phase: .completed,
            offers: FixtureCatalog.offers(for: product, observedAt: clock.now), freshness: .fresh))
        finder.close(product.id)
        await settle { !session.isResolving && session.slots.first?.phase == .completed }
        session.select(product.id)
        clock.advance(901)
        session.revalidate()
        session.revalidate()
        await settle { finder.requested.count == 2 }
        XCTAssertEqual(finder.requested.count, 2)
        XCTAssertEqual(FreshnessPolicy.freshness(of: session.selectedSlot!.comparison!, at: session.now), .saved)
        finder.emit(product.id, update: OfferLookupUpdate(phase: .completed,
            offers: FixtureCatalog.offers(for: product, observedAt: clock.now), freshness: .fresh))
        finder.close(product.id)
        await settle { FreshnessPolicy.freshness(of: session.selectedSlot!.comparison!, at: session.now) == .fresh }
        await settle { !session.isResolving }
        XCTAssertEqual(finder.requested.count, 2)
        session.reset()
    }

    func testFailedRefreshPreservesTimestampAndDoesNotLoop() async {
        let observed = Date()
        let clock = HeldClock(observed)
        let finder = ControlledFinder()
        let product = FixtureCatalog.products[0]
        let session = ShelfSession(identifier: FakeProductIdentifier(products: [product]), finder: finder, clock: { clock.now })
        session.scanSample()
        await settle { finder.requested.count == 1 }
        let offers = FixtureCatalog.offers(for: product, observedAt: observed)
        finder.emit(product.id, update: OfferLookupUpdate(phase: .completed, offers: offers, freshness: .fresh))
        finder.close(product.id)
        await settle { !session.isResolving }
        session.select(product.id)
        clock.advance(901)
        session.revalidate()
        await settle { finder.requested.count == 2 }
        finder.emit(product.id, update: OfferLookupUpdate(phase: .completed, offers: offers, freshness: .saved, reason: "Refresh failed; showing saved observation"))
        finder.close(product.id)
        await settle { !session.isResolving }
        XCTAssertEqual(finder.requested.count, 2)
        XCTAssertEqual(session.selectedSlot?.comparison?.observedAt, observed)
        XCTAssertEqual(session.selectedSlot?.comparison?.presentation(at: session.now), .saved)
        XCTAssertFalse(session.canSave(session.selectedSlot!))
        session.reset(); finder.finishAll()
    }

    func testManualPriceIsNotLookedUpAgainOnForeground() async {
        let clock = HeldClock(Date())
        let finder = ControlledFinder()
        let product = FixtureCatalog.products[0]
        let session = ShelfSession(identifier: FakeProductIdentifier(products: [product]), finder: finder, clock: { clock.now })
        session.scanSample()
        await settle { finder.requested.count == 1 }
        finder.emit(product.id, update: OfferLookupUpdate(phase: .completed,
            offers: FixtureCatalog.offers(for: product, observedAt: clock.now), freshness: .fresh))
        finder.close(product.id)
        await settle { !session.isResolving }
        session.select(product.id)
        await session.recordManualPrice(cents: 900, sku: "shelf-manual", retailer: "Example Store", store: "Mission St")
        clock.advance(901)
        session.revalidate()
        for _ in 0..<30 { await Task.yield() }
        XCTAssertEqual(finder.requested.count, 1)
        XCTAssertEqual(session.selectedSlot?.comparison?.scanned?.source, .manual)
        XCTAssertEqual(session.selectedSlot?.comparison?.scanned?.priceCents, 900)
        XCTAssertEqual(session.selectedSlot?.comparison?.presentation(at: session.now), .saved)
        session.reset(); finder.finishAll()
    }

    func testOfflineForegroundKeepsDatedComparisonWithoutLookup() async {
        let clock = HeldClock(Date())
        let finder = ControlledFinder()
        let product = FixtureCatalog.products[0]
        let session = ShelfSession(identifier: FakeProductIdentifier(products: [product]), finder: finder,
                                   clock: { clock.now }, isOnline: { false })
        session.scanSample()
        await settle { finder.requested.count == 1 }
        finder.emit(product.id, update: OfferLookupUpdate(phase: .completed,
            offers: FixtureCatalog.offers(for: product, observedAt: clock.now), freshness: .fresh))
        finder.close(product.id)
        await settle { !session.isResolving && session.slots.first?.phase == .completed }
        session.select(product.id)
        clock.advance(901)
        session.revalidate()
        for _ in 0..<30 { await Task.yield() }
        XCTAssertEqual(finder.requested.count, 1)
        XCTAssertEqual(session.selectedSlot?.comparison?.presentation(at: session.now), .saved)
        XCTAssertFalse(session.canSave(session.selectedSlot!))
        session.reset()
    }

    func testCrossStoreGapUsesConditionalOutlineAndCannotSave() async throws {
        let offers = RehearsalCatalog.offers
        let original = offers[1]
        let alternative = Offer(title: original.title, retailer: original.retailer, sku: original.sku,
            url: original.url, priceCents: original.priceCents, unitCount: original.unitCount,
            availability: original.availability,
            context: OfferContext(seller: "Target", store: "Another branch", fulfilment: "pickup", terms: original.context.terms),
            observedAt: original.observedAt, evidence: original.evidence)
        let request = SuitabilityRequest(intendedUse: RehearsalCatalog.intendedUse, scanned: offers[0], alternative: alternative)
        let judgment = try await FakeSuitabilityJudge(status: .comparable).judge(request)
        let pair = DeterministicTwinMatcher().compare(product: RehearsalCatalog.headline,
            scanned: offers[0], alternative: alternative, suitability: judgment, now: ReviewedKitFixture.replayTime)
        XCTAssertEqual(pair.verdict, .premium)
        XCTAssertEqual(pair.gap?.packDifferenceCents, 100)
        XCTAssertNotNil(pair.contextWarning)
        let slot = ShelfSlot(product: RehearsalCatalog.headline, comparison: pair, freshness: .fresh)
        let session = ShelfSession(clock: { ReviewedKitFixture.replayTime })
        XCTAssertTrue(session.outlineStyle(slot).dashed)
        XCTAssertLessThanOrEqual(session.outlineStyle(slot).width, 3)
        XCTAssertTrue(session.outlineLabel(slot).contains("Different stores"))
        XCTAssertFalse(session.canSave(slot))
    }

    func testRehearsalRejectsUnreviewedUseAndWrongPair() async throws {
        let offers = RehearsalCatalog.offers
        let changedUse = SuitabilityRequest(intendedUse: "Refills for my existing Venus handle", scanned: offers[0], alternative: offers[1])
        let result = try await RecordedSuitabilityJudge(judgments: [ReviewedKitFixture.judgment]).judge(changedUse)
        XCTAssertEqual(result.status, .insufficient)
        let wrongPair = SuitabilityRequest(intendedUse: RehearsalCatalog.intendedUse, scanned: offers[0], alternative: offers[0])
        let wrong = try await RecordedSuitabilityJudge(judgments: [ReviewedKitFixture.judgment]).judge(wrongPair)
        XCTAssertEqual(wrong.status, .insufficient)
    }

    func testHeadlineRehearsalPersistsAndRepeatTapPreservesTotal() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("rehearsal.json")
        let session = AppDependencies.rehearsal(storeURL: url, clock: { ReviewedKitFixture.replayTime })
        session.scanSample()
        await settle { session.slots.first?.comparison?.canSave(at: ReviewedKitFixture.replayTime) == true }
        session.select(RehearsalCatalog.headline.id)
        await session.saveSelected()
        XCTAssertEqual(session.potentialSavingsCents, 100)
        XCTAssertEqual(session.savedItems.count, 1)
        await session.saveSelected()
        XCTAssertEqual(session.potentialSavingsCents, 100)
        XCTAssertEqual(session.savedItems.count, 1)
        let reopened = AppDependencies.rehearsal(storeURL: url, clock: { ReviewedKitFixture.replayTime })
        await reopened.loadSavedItems()
        XCTAssertEqual(reopened.potentialSavingsCents, 100)
        XCTAssertEqual(reopened.savedItems.count, 1)
        XCTAssertTrue(reopened.isFixture)
    }

    func testManualPriceRecordsOneOfferWithoutInventingTwin() async {
        let finder = ControlledFinder()
        let session = ShelfSession(finder: finder, maxConcurrentLookups: 1)
        session.scanSample()
        await settle { finder.requested.count == 1 }
        let product = FixtureCatalog.products[0]
        finder.finish(product.id)
        await settle { session.slots.first?.phase == .completed }
        session.select(product.id)
        await session.recordManualPrice(cents: 229, sku: "shelf-123", retailer: "Example Store", store: "Mission St")
        XCTAssertEqual(session.selectedSlot?.comparison?.scanned?.priceCents, 229)
        XCTAssertEqual(session.selectedSlot?.comparison?.scanned?.source, .manual)
        XCTAssertEqual(session.selectedSlot?.comparison?.scanned?.context.store, "Mission St")
        XCTAssertNil(session.selectedSlot?.comparison?.alternative)
        XCTAssertFalse(session.canSave(session.selectedSlot!))
        session.reset(); finder.finishAll()
    }

    func testCameraBakesOrientationIntoUprightPixels() {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let original = UIGraphicsImageRenderer(size: CGSize(width: 100, height: 200), format: format).image { context in
            UIColor.red.setFill(); context.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
            UIColor.blue.setFill(); context.fill(CGRect(x: 0, y: 100, width: 100, height: 100))
        }
        let rotated = UIImage(cgImage: original.cgImage!, scale: 1, orientation: .right)
        let baked = CameraController.uprightImage(rotated)
        XCTAssertEqual(baked.imageOrientation, .up)
        XCTAssertEqual(baked.size, rotated.size)
        func pixel(x: Double) -> [UInt8] {
            let image = baked.cgImage!
            let crop = image.cropping(to: CGRect(x: Double(image.width) * x, y: Double(image.height) * 0.5, width: 1, height: 1))!
            var rgba = [UInt8](repeating: 0, count: 4)
            let bitmap = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
            let context = CGContext(data: &rgba, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: bitmap)!
            context.draw(crop, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return rgba
        }
        let left = pixel(x: 0.1), right = pixel(x: 0.9)
        XCTAssertGreaterThan(left[2], left[0], "Clockwise rotation puts blue on the left")
        XCTAssertGreaterThan(right[0], right[2], "Clockwise rotation puts red on the right")
    }

    private func settle(_ condition: () async -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
        for _ in 0..<1000 {
            if await condition() { return }
            await Task.yield()
        }
        XCTFail("Async condition did not settle", file: file, line: line)
    }
}

private actor HeldIdentifier: ProductIdentifier {
    private var continuation: CheckedContinuation<[ProductIdentity], Error>?
    var isWaiting: Bool { continuation != nil }
    func identify(imageData: Data) async throws -> [ProductIdentity] {
        try await withCheckedThrowingContinuation { continuation = $0 }
    }
    func resume() { continuation?.resume(returning: FixtureCatalog.products); continuation = nil }
}

final class ControlledFinder: OfferFinder, @unchecked Sendable {
    private let lock = NSLock()
    private var starts: [String] = []
    private var streams: [String: AsyncThrowingStream<OfferLookupUpdate, Error>.Continuation] = [:]
    var requested: [String] { lock.withLock { starts } }
    func offers(for product: ProductIdentity) -> AsyncThrowingStream<OfferLookupUpdate, Error> {
        AsyncThrowingStream { continuation in
            lock.withLock { starts.append(product.id); streams[product.id] = continuation }
        }
    }
    func emit(_ id: String, update: OfferLookupUpdate) { _ = lock.withLock { streams[id]?.yield(update) } }
    func finish(_ id: String) {
        lock.withLock {
            streams[id]?.yield(OfferLookupUpdate(phase: .completed, reason: "No matching price found"))
            streams[id]?.finish(); streams[id] = nil
        }
    }
    func close(_ id: String) { lock.withLock { streams[id]?.finish(); streams[id] = nil } }
    func finishAll() { lock.withLock { streams.values.forEach { $0.finish() }; streams = [:] } }
}

actor HeldJudge: SuitabilityJudge {
    private var pending: [(SuitabilityRequest, CheckedContinuation<SuitabilityJudgment, Error>)] = []
    private(set) var calls = 0
    func judge(_ request: SuitabilityRequest) async throws -> SuitabilityJudgment {
        calls += 1
        return try await withCheckedThrowingContinuation { pending.append((request, $0)) }
    }
    func release() async {
        let waiting = pending
        pending = []
        for (request, continuation) in waiting {
            continuation.resume(returning: try! await FakeSuitabilityJudge(status: .comparable).judge(request))
        }
    }
}

private final class HeldClock: @unchecked Sendable {
    private let lock = NSLock()
    private var date: Date
    init(_ date: Date) { self.date = date }
    var now: Date { lock.withLock { date } }
    func advance(_ seconds: TimeInterval) { lock.withLock { date.addTimeInterval(seconds) } }
}

private struct FaultIdentifier: ProductIdentifier {
    func identify(imageData: Data) async throws -> [ProductIdentity] {
        throw NSError(domain: "InternalDebugFailure", code: 7)
    }
}
