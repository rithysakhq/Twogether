import XCTest

@MainActor
final class JourneyTests: XCTestCase {
    func testExampleIsSeparate() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.buttons["Show me how"].waitForExistence(timeout: 12))
        app.buttons["Show me how"].tap()
        XCTAssertTrue(app.buttons["Open both notes"].waitForExistence(timeout: 4))
        app.buttons["Open both notes"].tap()
        XCTAssertTrue(app.staticTexts["Milo"].waitForExistence(timeout: 4))
        app.buttons["Get started"].tap()
        XCTAssertTrue(app.textFields["Email"].waitForExistence(timeout: 4))
    }
}
