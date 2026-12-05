#if targetEnvironment(simulator)
import XCTest
@testable import PinkTax

@MainActor
final class SimulatorShelfReplayTests: XCTestCase {
    func testReplayUsesStagedPhotoAndReportsUnreadableInput() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let session = ShelfSession(isRehearsal: false)

        session.replayShelfPhoto(at: url)
        XCTAssertNil(session.photo)
        XCTAssertNotNil(session.message)

        let image = SampleShelf.image()
        try XCTUnwrap(image.jpegData(compressionQuality: 0.8)).write(to: url)
        session.replayShelfPhoto(at: url)
        XCTAssertEqual(session.photo?.size, image.size)
        XCTAssertTrue(session.identifying)
        session.reset()

        let fixture = AppDependencies.rehearsal()
        fixture.replayShelfPhoto(at: url)
        XCTAssertNil(fixture.photo, "Recorded product identities cannot be overlaid on an arbitrary photo.")
        XCTAssertNotNil(fixture.message)
    }
}
#endif
