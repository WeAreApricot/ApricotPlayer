import XCTest

final class NavigationTests: XCTestCase {
    @MainActor func testLaunchAndBack() throws {
        let app = XCUIApplication()
        app.launch()
        let files = app.buttons["open.files"]
        XCTAssertTrue(files.waitForExistence(timeout: 10))
        files.tap()
        XCTAssertTrue(app.navigationBars["Datoteke"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(files.waitForExistence(timeout: 5))
        XCTAssertTrue(files.isHittable)
        app.buttons["open.settings"].tap()
        XCTAssertTrue(app.navigationBars["Nastavitve"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["open.link"].waitForExistence(timeout: 5))
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .trait, .hitRegion])
    }

    @MainActor func testSaveForLaterAndRelaunch() {
        let app = XCUIApplication()
        app.launch()
        let link = app.buttons["open.link"]
        XCTAssertTrue(link.waitForExistence(timeout: 10))
        link.tap()
        let address = app.textFields["link.address"]
        XCTAssertTrue(address.waitForExistence(timeout: 5))
        address.tap()
        address.typeText("https://example.invalid/check.m4a")
        app.buttons["link.save"].tap()
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        let later = app.buttons["open.later"]
        XCTAssertTrue(later.waitForExistence(timeout: 10))
        later.tap()
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "check.m4a")).firstMatch.waitForExistence(timeout: 5))
    }
}
