import PinkTaxCore
import UIKit
import XCTest
@testable import PinkTax

@MainActor
final class RehearsalInputTests: XCTestCase {
    func testRehearsalRefusesArbitraryPhotoThenAcceptsExplicitSample() async {
        let identifier = CountingIdentifier()
        let session = ShelfSession(identifier: identifier)
        session.scan(SampleShelf.image())
        await settle { !session.identifying }
        XCTAssertNil(session.photo)
        XCTAssertEqual(identifier.calls, 0)
        XCTAssertNotNil(session.message)
        session.scanSample()
        await settle { identifier.calls == 1 }
        XCTAssertNotNil(session.photo)
        session.reset()
    }

    func testRehearsalCropPreservesSampleAndDoesNotIdentifyAgain() async {
        let identifier = CountingIdentifier()
        let session = ShelfSession(identifier: identifier)
        session.scanSample()
        await settle { identifier.calls == 1 && !session.isResolving }
        let original = session.photo?.jpegData(compressionQuality: 0.8)
        session.cropAndRescan(at: CGPoint(x: 0.5, y: 0.5))
        for _ in 0..<30 { await Task.yield() }
        XCTAssertEqual(session.photo?.jpegData(compressionQuality: 0.8), original)
        XCTAssertEqual(identifier.calls, 1)
        XCTAssertNotNil(session.message)
        session.reset()
    }

    func testLiveInputStillIdentifiesArbitraryPhoto() async {
        let identifier = CountingIdentifier()
        let session = ShelfSession(identifier: identifier, isRehearsal: false)
        let image = UIGraphicsImageRenderer(size: CGSize(width: 80, height: 90)).image { _ in UIColor.red.setFill(); UIRectFill(CGRect(x: 0, y: 0, width: 80, height: 90)) }
        session.scan(image)
        await settle { identifier.calls == 1 }
        XCTAssertEqual(session.photo?.size, image.size)
        session.reset()
    }

    private func settle(_ condition: () -> Bool) async {
        for _ in 0..<1000 { if condition() { return }; await Task.yield() }
        XCTFail("Input did not settle")
    }
}

private final class CountingIdentifier: ProductIdentifier, @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var calls: Int { lock.withLock { count } }
    func identify(imageData: Data) async throws -> [ProductIdentity] {
        lock.withLock { count += 1 }
        return []
    }
}
