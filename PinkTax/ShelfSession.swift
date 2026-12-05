import Foundation
import PinkTaxCore
import SwiftUI
import UIKit

enum ShelfPhotoSource { case camera, library, sample, composed }

struct ShelfSlot: Identifiable {
    var product: ProductIdentity
    var comparison: Comparison?
    var phase: LookupPhase = .pending
    var freshness: Freshness = .unknown
    var reason: String?
    var manualOffer: Offer?
    var lookup: OfferLookupUpdate?
    var id: String { product.id }
}

@MainActor
final class ShelfSession: ObservableObject {
    @Published private(set) var photoSource: ShelfPhotoSource = .camera
    var photoFromLibrary: Bool { photoSource == .library }
    @Published private(set) var photo: UIImage?
    @Published private(set) var slots: [ShelfSlot] = []
    @Published private(set) var identifying = false
    @Published private(set) var isResolving = false
    @Published private(set) var message: String?
    @Published private(set) var savedItems: [DodgedItem] = []
    @Published private(set) var now: Date
    let isFixture: Bool
    @Published var selectedProductID: String?
    #if DEBUG
    private(set) var debugDiagnostic: String?
    #endif
    private let defaultUse: String?
    private let clock: @Sendable () -> Date
    private let prepare: @Sendable () async -> Void
    private let isOnline: @Sendable () -> Bool
    private var preparation: Task<Void, Never>?
    private let identifier: any ProductIdentifier
    private let finder: any OfferFinder
    private let maxConcurrentLookups: Int
    private let matcher: any TwinMatcher
    private let judge: any SuitabilityJudge
    private struct JudgmentKey: Hashable {
        let scanned: String
        let alternative: String
        let use: String
    }
    private var judgments: [JudgmentKey: SuitabilityJudgment] = [:]
    private var inFlightJudgments: [JudgmentKey: Task<SuitabilityJudgment, Error>] = [:]
    private let store: any DodgeStore
    private var pending: [String] = []
    private var activeProductIDs = Set<String>()
    private var generation = UUID()
    private var scanTask: Task<Void, Never>?

    init(identifier: any ProductIdentifier = FakeProductIdentifier(),
         finder: any OfferFinder = FakeOfferFinder(),
         matcher: any TwinMatcher = DeterministicTwinMatcher(),
         judge: any SuitabilityJudge = FakeSuitabilityJudge(status: .comparable),
         store: any DodgeStore = FakeDodgeStore(),
         isRehearsal: Bool = true,
         clock: @escaping @Sendable () -> Date = { Date() },
         defaultUse: String? = nil,
         prepare: @escaping @Sendable () async -> Void = {},
         isOnline: @escaping @Sendable () -> Bool = { true },
         maxConcurrentLookups: Int = 5) {
        self.identifier = identifier; self.finder = finder
        self.maxConcurrentLookups = min(5, max(1, maxConcurrentLookups))
        self.matcher = matcher; self.judge = judge; self.store = store
        self.isFixture = isRehearsal
        self.clock = clock; self.now = clock(); self.defaultUse = defaultUse; self.prepare = prepare; self.isOnline = isOnline
    }

    var potentialSavingsCents: Int { savedItems.reduce(0) { $0 + $1.potentialSavingsCents } }
    var selectedSlot: ShelfSlot? { slots.first { $0.id == selectedProductID } }
    var resolvedCount: Int { slots.filter { $0.phase == .completed }.count }

    private func prepareOnce() async {
        if preparation == nil { preparation = Task { await prepare() } }
        await preparation?.value
    }

    func loadSavedItems() async {
        await prepareOnce()
        do { savedItems = try await store.items() }
        catch {
            recordDiagnostic(error)
            message = "Your saved list is unavailable. Your existing data has not been replaced."
        }
    }

    #if DEBUG && targetEnvironment(simulator)
    func replayShelfPhoto(at url: URL) {
        guard !isFixture else {
            reset()
            message = "Build the live simulator app to identify products in your photo."
            return
        }
        guard let image = UIImage(contentsOfFile: url.path) else {
            reset()
            message = "Simulator replay needs a readable shelf-replay.jpg in Documents."
            return
        }
        scan(image)
    }
    #endif

    func importShelfPhoto(_ data: Data?) {
        guard let data, let image = UIImage(data: data) else {
            message = "Couldn’t open that photo. Choose another shelf photo."
            return
        }
        scan(CameraController.uprightImage(image), source: .library)
    }

    func scanSample() {
        guard isFixture else { return }
        startScan(SampleShelf.image())
    }

    func scan(_ image: UIImage, source: ShelfPhotoSource = .camera) {
        guard !isFixture else {
            message = "This is a recorded sample. Use Sample to explore the saved comparisons."
            return
        }
        startScan(image)
        photoSource = source
    }

    private func startScan(_ image: UIImage) {
        reset()
        photo = image
        identifying = true
        let token = generation
        scanTask = Task { [weak self] in
            guard let self else { return }
            guard let bytes = image.jpegData(compressionQuality: 0.85) else {
                identifying = false
                message = "Photo could not be prepared. Reframe and try again."
                return
            }
            do {
                await prepareOnce()
                guard generation == token, !Task.isCancelled else { return }
                let products = try await identifier.identify(imageData: bytes)
                guard generation == token, !Task.isCancelled else { return }
                identifying = false
                guard !products.isEmpty else {
                    message = "No readable labels. Move closer to the brand and count, then retry."
                    return
                }
                slots = products.map { ShelfSlot(product: $0) }
                pending = products.map(\.id)
                await resolveQueue(token: token)
            } catch {
                guard generation == token, !Task.isCancelled else { return }
                identifying = false
                recordDiagnostic(error)
                message = "Labels could not be read. Move closer to the brand and pack count, then retry."
            }
        }
    }

    func reset() {
        generation = UUID()
        scanTask?.cancel()
        scanTask = nil
        photoSource = .camera
        photo = nil; slots = []; pending = []
        activeProductIDs = []; isResolving = false
        inFlightJudgments.values.forEach { $0.cancel() }; inFlightJudgments = [:]
        selectedProductID = nil; message = nil; identifying = false
    }

    func select(_ productID: String) {
        revalidate()
        guard let slot = slots.first(where: { $0.id == productID }) else { return }
        if slot.phase != .completed, slot.comparison == nil {
            if let index = pending.firstIndex(of: productID) {
                pending.remove(at: index); pending.insert(productID, at: 0)
            }
            message = "Checking \(slot.product.name) next."
        } else { selectedProductID = productID }
    }

    func revalidate(refresh: Bool = true) {
        now = clock()
        guard refresh, isOnline(), !identifying, photo != nil else { return }
        for slot in slots {
            guard slot.manualOffer == nil, let pair = slot.comparison,
                  pair.scanned != nil, pair.alternative != nil,
                  FreshnessPolicy.freshness(of: pair, at: now) != .fresh,
                  !activeProductIDs.contains(slot.id), !pending.contains(slot.id) else { continue }
            pending.append(slot.id)
        }
        guard !pending.isEmpty, !isResolving else { return }
        isResolving = true
        let token = generation
        scanTask = Task { [weak self] in await self?.resolveQueue(token: token) }
    }

    private func resolveQueue(token: UUID) async {
        guard generation == token else { return }
        isResolving = true
        defer {
            if generation == token { isResolving = false; activeProductIDs = []; now = clock() }
        }
        await withTaskGroup(of: Void.self) { group in
            var running = 0
            while generation == token, !Task.isCancelled {
                while running < maxConcurrentLookups, !pending.isEmpty {
                    let productID = pending.removeFirst()
                    guard let product = slots.first(where: { $0.id == productID })?.product else { continue }
                    activeProductIDs.insert(productID)
                    running += 1
                    group.addTask { await self.resolveProduct(product, token: token) }
                }
                guard running > 0 else { break }
                await group.next()
                running -= 1
            }
            if generation != token || Task.isCancelled { group.cancelAll() }
        }
        guard generation == token else { return }
        revalidate(refresh: false)
    }

    private func resolveProduct(_ product: ProductIdentity, token: UUID) async {
        guard generation == token, !Task.isCancelled else { return }
        defer { if generation == token { activeProductIDs.remove(product.id) } }
        do {
            for try await update in finder.offers(for: product) {
                guard generation == token, !Task.isCancelled else { return }
                await apply(update, to: product, token: token)
            }
        } catch {
            guard generation == token, let index = slots.firstIndex(where: { $0.id == product.id }) else { return }
            slots[index].phase = .completed
            recordDiagnostic(error)
            slots[index].reason = "Prices couldn't be checked. Reconnect and try again."
        }
    }

    private func judgment(for request: SuitabilityRequest, use: String, token: UUID) async throws -> SuitabilityJudgment {
        let key = JudgmentKey(scanned: request.scanned.offerKey, alternative: request.alternative.offerKey, use: use)
        if let cached = judgments[key] { return cached }
        if let task = inFlightJudgments[key] { return try await task.value }
        let judge = self.judge
        let task = Task {
            let result = try await judge.judge(request)
            try Task.checkCancellation()
            return result
        }
        inFlightJudgments[key] = task
        defer { if generation == token { inFlightJudgments[key] = nil } }
        let result = try await task.value
        guard generation == token else { throw CancellationError() }
        judgments[key] = result
        return result
    }

    private func apply(_ update: OfferLookupUpdate, to original: ProductIdentity, token: UUID) async {
        guard generation == token, let index = slots.firstIndex(where: { $0.id == original.id }) else { return }
        if let resolved = update.resolvedProduct {
            guard resolved.id == original.id, resolved.box == original.box else {
                slots[index].phase = .completed
                slots[index].reason = "The listing needs confirmation for this product. Try a closer photo."
                return
            }
            slots[index].product = resolved
        }
        let product = slots[index].product
        slots[index].phase = update.phase
        slots[index].freshness = update.freshness
        slots[index].reason = update.reason
        guard !update.offers.isEmpty || update.isTerminal else { return }
        slots[index].lookup = update
        if let manual = slots[index].manualOffer {
            slots[index].comparison = matcher.compare(product: product, scanned: manual, alternative: slots[index].comparison?.alternative, now: clock())
            return
        }
        slots[index].comparison = matcher.match(product: product, lookup: update, now: clock())
        now = clock()
        let use = defaultUse ?? "Ordinary use of " + product.name + ", supported by the two listings. State preference-dependent fit as a condition."
        let requests = matcher.suitabilityRequests(product: product, lookup: update, intendedUse: use)
        var accepted: [SuitabilityJudgment] = []
        for request in requests {
            do {
                let judgment = try await self.judgment(for: request, use: use, token: token)
                guard generation == token, !Task.isCancelled,
                      let current = slots.firstIndex(where: { $0.id == product.id }) else { return }
                guard slots[current].manualOffer == nil else { return }
                accepted.append(judgment)
                slots[current].comparison = matcher.match(product: product, lookup: update, suitability: accepted, now: clock())
                now = clock()
            } catch {
                guard generation == token, let current = slots.firstIndex(where: { $0.id == product.id }) else { return }
                guard slots[current].manualOffer == nil else { return }
                recordDiagnostic(error)
                slots[current].reason = "Comparison details couldn't be checked. Try again."
            }
        }
    }

    func recordManualPrice(cents: Int, sku: String, retailer: String, store: String) async {
        guard cents > 0, !sku.isEmpty, !retailer.isEmpty, !store.isEmpty,
              let slot = selectedSlot, let index = slots.firstIndex(where: { $0.id == slot.id }) else { return }
        let product = slot.product
        let source = "pinktax://manual/" + UUID().uuidString
        let manual = Offer(title: product.name, retailer: retailer, sku: sku,
                           url: URL(string: source)!, priceCents: cents, unitCount: product.unitCount,
                           availability: .unknown,
                           context: OfferContext(seller: retailer, store: store, fulfilment: "in-store", terms: "shelf price for one pack"),
                           observedAt: clock(), source: .manual,
                           evidence: OfferEvidence(brand: product.brand, selectedVariant: product.variant,
                                                   unitName: product.unitName, specs: product.specs,
                                                   marketedTo: product.marketedTo, audienceEvidence: product.audienceEvidence,
                                                   source: source))
        slots[index].manualOffer = manual
        slots[index].phase = .completed
        slots[index].freshness = .fresh
        slots[index].comparison = matcher.compare(product: product, scanned: manual, alternative: slot.comparison?.alternative, now: clock())
        slots[index].reason = "Shelf price saved for this product and store. The other offer still needs matching terms and verified details."
        now = clock()
    }

    func cropAndRescan(at point: CGPoint) {
        guard !isFixture else {
            message = "The sample keeps its original photo. Choose an outline to view its recorded comparison."
            return
        }
        guard let photo, let cgImage = photo.cgImage else { return }
        let width = CGFloat(cgImage.width), height = CGFloat(cgImage.height)
        let cropWidth = width * 0.45, cropHeight = height * 0.55
        let rect = CGRect(x: min(width - cropWidth, max(0, point.x * width - cropWidth / 2)),
                          y: min(height - cropHeight, max(0, point.y * height - cropHeight / 2)),
                          width: cropWidth, height: cropHeight).integral
        guard let cropped = cgImage.cropping(to: rect) else { return }
        scan(UIImage(cgImage: cropped), source: photoSource)
    }

    func saveSelected() async {
        revalidate()
        guard let slot = selectedSlot, let comparison = slot.comparison,
              canSave(slot) else { message = "This comparison needs fresh, verified offers before saving."; return }
        do {
            switch try await store.save(comparison, at: now) {
            case .saved: message = "Added to your potential savings."; UINotificationFeedbackGenerator().notificationOccurred(.success)
            case .alreadySaved: message = "Already saved. Your total is unchanged."
            case .rejected(let reason): message = reason
            }
            await loadSavedItems()
        } catch {
            recordDiagnostic(error)
            message = "Your list couldn't be saved. Try again."
        }
    }

    private func recordDiagnostic(_ error: Error) {
        #if DEBUG
        debugDiagnostic = String(reflecting: error)
        #endif
    }

    func canSave(_ slot: ShelfSlot) -> Bool {
        slot.comparison?.presentation(at: now) == .verifiedPremium
    }
}
