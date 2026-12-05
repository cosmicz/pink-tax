import UIKit
import XCTest
@testable import PinkTax

@MainActor
final class PhotoImportTests: XCTestCase {
    func testRecordedSessionRefusesASelectedPhoto() throws {
        let session = AppDependencies.rehearsal()
        let data = try XCTUnwrap(SampleShelf.image().jpegData(compressionQuality: 0.8))
        session.importShelfPhoto(data)
        XCTAssertNil(session.photo)
        XCTAssertFalse(session.photoFromLibrary)
        XCTAssertNotNil(session.message)
    }

    func testImportedPhotoScansAndKeepsItsSourceWhenCropped() throws {
        let session = ShelfSession(isRehearsal: false)
        session.importShelfPhoto(Data())
        XCTAssertNil(session.photo)
        XCTAssertNotNil(session.message)

        let data = try XCTUnwrap(SampleShelf.image().jpegData(compressionQuality: 0.8))
        session.importShelfPhoto(data)
        XCTAssertTrue(session.identifying)
        XCTAssertTrue(session.photoFromLibrary)
        let full = try XCTUnwrap(session.photo)
        session.cropAndRescan(at: CGPoint(x: 0.5, y: 0.5))
        XCTAssertLessThan(try XCTUnwrap(session.photo).size.width, full.size.width)
        XCTAssertTrue(session.photoFromLibrary)
        session.reset()
        XCTAssertFalse(session.photoFromLibrary)
    }
}
