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
        XCTAssertTrue(app.buttons["open.settings"].waitForExistence(timeout: 5))
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .trait, .hitRegion])
    }

    @MainActor func testSaveForLaterAndRelaunch() {
        let app = XCUIApplication()
        app.launch()
        let menu = app.buttons["open.menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        menu.tap()
        let link = app.buttons["menu.link"]
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        link.tap()
        let address = app.textFields["link.address"]
        XCTAssertTrue(address.waitForExistence(timeout: 5))
        address.tap()
        let filename = "check-\(UUID().uuidString.prefix(8)).m4a"
        address.typeText("https://example.invalid/" + filename)
        app.buttons["link.save"].tap()
        XCTAssertTrue(address.waitForNonExistence(timeout: 5))
        app.terminate()
        app.launch()
        app.tabBars.buttons["Knjižnica"].tap()
        let later = app.buttons["open.later"]
        XCTAssertTrue(later.waitForExistence(timeout: 10))
        later.tap()
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label CONTAINS %@", filename)).firstMatch.waitForExistence(timeout: 5))
    }
}
