import XCTest

@MainActor
final class CameraJourneyTests: XCTestCase {
    func testCameraToComparisonAndBackWithoutTyping() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()

        let sample = app.buttons["sample-shelf"]
        XCTAssertTrue(sample.waitForExistence(timeout: 10))
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allowCamera = springboard.alerts.buttons["Allow"]
        if allowCamera.waitForExistence(timeout: 3) {
            allowCamera.tap()
        }
        XCTAssertFalse(app.textFields.firstMatch.exists, "Camera launch must work without a purpose field.")
        let savings = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Saved items,")).firstMatch
        XCTAssertTrue(savings.exists)
        let originalSavings = savings.label
        sample.tap()

        let headline = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Venus Extra Smooth Sensitive")).firstMatch
        XCTAssertTrue(headline.waitForExistence(timeout: 10))
        headline.tap()

        XCTAssertTrue(app.navigationBars["The comparison"].waitForExistence(timeout: 5))
        for price in ["$14.99", "$13.99"] {
            let amount = app.scrollViews.staticTexts[price]
            XCTAssertTrue(amount.exists)
            for _ in 0..<6 where !amount.isHittable {
                app.scrollViews.firstMatch.swipeUp()
            }
            XCTAssertTrue(amount.isHittable, "The shopper must be able to read each offer price.")
        }
        XCTAssertFalse(app.textFields.firstMatch.exists)
        app.buttons["Done"].tap()

        let unreadable = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Unreadable label")).firstMatch
        XCTAssertTrue(unreadable.waitForExistence(timeout: 5))
        unreadable.tap()
        XCTAssertTrue(app.navigationBars["The comparison"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Dodge it"].exists)

        let retry = app.scrollViews.buttons["Reframe & retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        retry.tap()
        XCTAssertTrue(sample.waitForExistence(timeout: 5))
        XCTAssertFalse(app.textFields.firstMatch.exists)

        app.terminate()
        app.launch()
        XCTAssertTrue(savings.waitForExistence(timeout: 10))
        XCTAssertEqual(savings.label, originalSavings, "Inspecting two products must leave the saved total unchanged.")
        savings.tap()
        XCTAssertTrue(app.navigationBars["Dodged list"].waitForExistence(timeout: 5))
    }
}
