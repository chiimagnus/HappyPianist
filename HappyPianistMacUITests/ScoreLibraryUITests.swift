import XCTest

@MainActor
final class ScoreLibraryUITests: XCTestCase {
    func testLibraryShortcutOpensTheWindowAndImportPanel() throws {
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier: "com.chiimagnus.HappyPianistMac.UIAcceptance")
        let isolatedApp = try XCTUnwrap(app.state == .notRunning ? app : nil, "Do not attach to a running test app")
        isolatedApp.launchArguments = ["-AppleLanguages", "(en)", "-ApplePersistenceIgnoreState", "YES"]
        isolatedApp.launch()
        defer { isolatedApp.terminate() }

        XCTAssertFalse(isolatedApp.windows["曲谱资源库"].exists)
        isolatedApp.typeKey("l", modifierFlags: [.command, .shift])
        let window = isolatedApp.windows["曲谱资源库"]
        XCTAssertTrue(window.waitForExistence(timeout: 15))
        let importButton = window.buttons["library.import"]
        XCTAssertTrue(importButton.wait(for: \.isEnabled, toEqual: true, timeout: 15))
        importButton.click()
        let sheet = window.sheets.firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 10))
        isolatedApp.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 10))
        XCTAssertTrue(window.exists)
    }
}
