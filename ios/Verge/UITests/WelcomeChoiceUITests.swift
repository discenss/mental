import XCTest

@MainActor final class WelcomeChoiceUITests: XCTestCase {
    func testCanChangeMindBeforeSignIn() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-verge_qa_reset", "YES", "-AppleLanguages", "(ru)", "-AppleLocale", "ru_RU",
                               "-ridge_base_url_override", "http://127.0.0.1:49617"]
        app.launch()
        for route in ["welcome.map", "welcome.questions", "welcome.signIn"] {
            XCTAssertTrue(app.buttons[route].waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["welcome.catalog"].exists)
            app.buttons[route].tap()
            XCTAssertTrue(app.buttons["welcome.back"].waitForExistence(timeout: 5))
            app.buttons["welcome.back"].tap()
        }
        XCTAssertTrue(app.buttons["welcome.map"].waitForExistence(timeout: 5))
    }
}
