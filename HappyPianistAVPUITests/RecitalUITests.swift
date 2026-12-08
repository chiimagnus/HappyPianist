import XCTest

/// Real library and volumetric scene, with no fixed screen coordinates or mocked session.
final class RecitalUITests: XCTestCase {
    @MainActor
    private func launch() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        return app
    }

    @MainActor
    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id]
    }

    @MainActor
    private func ready(_ item: XCUIElement, timeout: TimeInterval = 30,
                       file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(item.waitForExistence(timeout: timeout), "Missing \(item)", file: file, line: line)
        XCTAssertTrue(item.wait(for: \.isEnabled, toEqual: true, timeout: timeout), "Disabled \(item)", file: file, line: line)
        XCTAssertTrue(item.wait(for: \.isHittable, toEqual: true, timeout: timeout), "Not hittable \(item)", file: file, line: line)
    }

    @MainActor
    private func openRecital(_ app: XCUIApplication) -> String {
        let libraryTitle = element(app, "library.selectedTitle")
        XCTAssertTrue(libraryTitle.waitForExistence(timeout: 30), "Requires bundled test scores")
        let title = libraryTitle.label
        let entry = element(app, "library.recital")
        ready(entry)
        entry.tap()
        let recitalTitle = element(app, "recital.title")
        XCTAssertTrue(recitalTitle.wait(for: \.label, toEqual: title, timeout: 30))
        XCTAssertTrue(entry.waitForNonExistence(timeout: 30), "Library must not overlap the volume")
        ready(element(app, "recital.lifeSize"), timeout: 60)
        XCTAssertTrue(element(app, "recital.scale").waitForExistence(timeout: 60), "Stage must finish loading")
        return title
    }

    @MainActor
    private func closeRecital(_ app: XCUIApplication, title: String) {
        let close = element(app, "recital.close")
        ready(close)
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 30))
        let libraryTitle = element(app, "library.selectedTitle")
        XCTAssertTrue(libraryTitle.wait(for: \.label, toEqual: title, timeout: 30))
        ready(element(app, "library.recital"))
        XCTAssertFalse(element(app, "recital.scale").exists)
    }

    @MainActor
    private func scale(_ app: XCUIApplication) throws -> Int {
        let item = element(app, "recital.scale")
        let value = try XCTUnwrap(item.value as? String, "Rendered scale has no accessibility value")
        return try XCTUnwrap(Int(value.filter(\.isNumber)), "Unexpected scale: \(value)")
    }

    @MainActor
    private func waitForScale(_ item: XCUIElement, percent: Int) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "\(percent)%"), object: item)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 30), .completed)
    }

    @MainActor
    private func selectAngle(_ app: XCUIApplication, _ title: String) {
        let item = app.buttons.matching(NSPredicate(format: "label == %@ OR identifier == %@", title, "recital.angle.\(title)")).firstMatch
        ready(item)
        item.tap()
        XCTAssertTrue(item.wait(for: \.isSelected, toEqual: true, timeout: 10), "Angle did not become selected: \(title)")
    }

    @MainActor
    func testOpenCloseAndReopenSelectedScore() throws {
        let app = launch()
        for _ in 0..<3 {
            let title = openRecital(app)
            XCTAssertTrue(try (1..<100).contains(scale(app)))
            XCTAssertFalse(app.descendants(matching: .any)["贴地"].exists)
            closeRecital(app, title: title)
        }
    }

    @MainActor
    func testMissingArchiveShowsStaticPreviewNotPlayback() throws {
        let app = launch()
        let selected = element(app, "library.selectedTitle")
        XCTAssertTrue(selected.waitForExistence(timeout: 30))
        if selected.label == "Gymnopédie n° 1" {
            let records = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "library.record."))
            let other = try XCTUnwrap(records.allElementsBoundByIndex.first {
                $0.label != "Gymnopédie n° 1" && $0.isHittable
            })
            let title = other.label
            other.tap()
            XCTAssertTrue(selected.wait(for: \.label, toEqual: title, timeout: 30))
        }
        let title = openRecital(app)
        // Test with a bundled score without a matching R1Recitals archive.
        XCTAssertTrue(element(app, "recital.noArchive").waitForExistence(timeout: 30))
        XCTAssertTrue(element(app, "recital.staticPreview").exists)
        XCTAssertFalse(app.buttons["播放"].exists, "Must not offer unrelated playback")
        closeRecital(app, title: title)
    }

    @MainActor
    func testAllViewpointsPreserveScaleInBothSizeModes() throws {
        let app = launch()
        let title = openRecital(app)
        let initialScale = try scale(app)
        for angle in ["琴键侧", "另一侧", "琴尾", "观众"] {
            selectAngle(app, angle)
            XCTAssertEqual(try scale(app), initialScale)
        }
        let lifeSize = element(app, "recital.lifeSize")
        ready(lifeSize)
        lifeSize.tap()
        let percent = element(app, "recital.scale")
        waitForScale(percent, percent: 100)
        for angle in ["琴键侧", "另一侧", "琴尾", "观众"] {
            selectAngle(app, angle)
            XCTAssertEqual(try scale(app), 100)
        }
        ready(lifeSize)
        lifeSize.tap()
        waitForScale(percent, percent: initialScale)
        closeRecital(app, title: title)
    }

    @MainActor
    func testRelaunchFromRecitalRestoresLibraryNotEmptyVolume() {
        let app = launch()
        _ = openRecital(app)
        app.terminate()
        app.launch()
        ready(element(app, "library.recital"))
        XCTAssertFalse(element(app, "recital.close").exists)
        let title = openRecital(app)
        closeRecital(app, title: title)
    }

    @MainActor
    func testLibrarySelectionDoesNotPlayOrImportAudio() throws {
        let app = launch()
        let selected = element(app, "library.selectedTitle")
        XCTAssertTrue(selected.waitForExistence(timeout: 30))
        let title = selected.label
        let records = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "library.record."))
        let record = try XCTUnwrap(records.allElementsBoundByIndex.first { $0.label == title && $0.isHittable })
        record.tap()
        for label in ["播放", "暂停", "导入音频"] {
            XCTAssertFalse(app.buttons[label].exists)
        }
        XCTAssertEqual(app.sliders.count, 0)
        XCTAssertEqual(openRecital(app), title)
        closeRecital(app, title: title)
        XCTAssertFalse(app.buttons["播放"].exists)
    }

    @MainActor
    func testCloseImmediatelyAfterOpeningAllowsReopen() {
        let app = launch()
        let libraryTitle = element(app, "library.selectedTitle")
        XCTAssertTrue(libraryTitle.waitForExistence(timeout: 30))
        let title = libraryTitle.label
        let entry = element(app, "library.recital")
        ready(entry)
        entry.tap()
        // Close as soon as the close control is available, without waiting for stage readiness.
        closeRecital(app, title: title)
        XCTAssertEqual(openRecital(app), title)
        closeRecital(app, title: title)
    }

    @MainActor
    func testSelectedRecordChangesRecitalTitle() throws {
        let app = launch()
        let libraryTitle = element(app, "library.selectedTitle")
        XCTAssertTrue(libraryTitle.waitForExistence(timeout: 30))
        let original = libraryTitle.label
        let records = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "library.record."))
        let other = try XCTUnwrap(records.allElementsBoundByIndex.first { $0.label != original && $0.isHittable },
                                  "Requires at least two visible bundled scores")
        let title = other.label
        other.tap()
        XCTAssertTrue(libraryTitle.wait(for: \.label, toEqual: title, timeout: 30))
        XCTAssertNotEqual(title, original)
        XCTAssertEqual(openRecital(app), title)
        closeRecital(app, title: title)
    }
}
