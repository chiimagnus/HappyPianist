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
        if item.exists && item.isEnabled && item.isHittable { return }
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

    private let referenceTitle = "Gymnopédie n° 1"

    @MainActor
    private func tap(_ item: XCUIElement, timeout: TimeInterval = 30) {
        ready(item, timeout: timeout)
        item.tap()
    }

    @MainActor
    private func records(_ app: XCUIApplication) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "library.record."))
    }

    @MainActor
    private func selectReference(_ app: XCUIApplication) {
        let selected = element(app, "library.selectedTitle")
        XCTAssertTrue(selected.waitForExistence(timeout: 30))
        if selected.label == referenceTitle { return }
        for _ in 0..<8 {
            let visibleRecords = records(app).allElementsBoundByIndex.filter(\.isHittable)
            if let record = visibleRecords.first(where: { $0.label == referenceTitle }) {
                tap(record)
                assertLabel(selected, referenceTitle)
                return
            }
            guard let current = visibleRecords.first(where: { $0.label == selected.label }) else {
                XCTFail("Current library record is not reachable")
                return
            }
            current.swipeRight()
        }
        XCTFail("Could not reach the first bundled reference score")
    }

    @MainActor
    private func openReference(_ app: XCUIApplication) {
        selectReference(app)
        XCTAssertEqual(openRecital(app), referenceTitle)
        ready(element(app, "recital.playPause"), timeout: 90)
        XCTAssertEqual(element(app, "recital.duration").label, "3:23")
        XCTAssertEqual(element(app, "recital.position").label, "0:00")
        XCTAssertTrue(element(app, "recital.staticPreview").label.contains("人物动作尚未完成"))
        XCTAssertFalse(element(app, "recital.noArchive").exists)
    }

    @MainActor
    private func openUnarchived(_ app: XCUIApplication) throws -> String {
        let selected = element(app, "library.selectedTitle")
        XCTAssertTrue(selected.waitForExistence(timeout: 30))
        if selected.label == referenceTitle {
            let item = try XCTUnwrap(records(app).allElementsBoundByIndex.first {
                $0.label != referenceTitle && $0.isHittable
            }, "Requires a second bundled score without an archive")
            let title = item.label
            tap(item)
            assertLabel(selected, title)
        }
        let title = openRecital(app)
        XCTAssertNotEqual(title, referenceTitle)
        XCTAssertTrue(element(app, "recital.noArchive").waitForExistence(timeout: 60))
        return title
    }

    @MainActor
    private func assertValue(_ item: XCUIElement, _ value: String) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: item)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 15), .completed, "Expected \(value) for \(item)")
    }

    @MainActor
    private func assertLabel(_ item: XCUIElement, _ label: String, timeout: TimeInterval = 30) {
        XCTAssertTrue(item.wait(for: \.label, toEqual: label, timeout: timeout))
    }

    @MainActor
    private func advance(_ app: XCUIApplication) {
        let clock = element(app, "recital.position")
        let before = clock.label
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", before), object: clock)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 12), .completed)
    }

    @MainActor
    private func pause(_ app: XCUIApplication) {
        let button = element(app, "recital.playPause")
        assertLabel(button, "暂停")
        tap(button)
        assertLabel(button, "播放")
        ready(button)
    }

    @MainActor
    private func play(_ app: XCUIApplication) {
        let button = element(app, "recital.playPause")
        assertLabel(button, "播放")
        tap(button)
        assertLabel(button, "暂停")
    }

    @MainActor
    private func position(_ app: XCUIApplication) throws -> Int {
        let parts = element(app, "recital.position").label.split(separator: ":").compactMap { Int($0) }
        XCTAssertEqual(parts.count, 2)
        return try XCTUnwrap(parts.first) * 60 + (parts.last ?? 0)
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
        let title = try openUnarchived(app)
        XCTAssertTrue(element(app, "recital.staticPreview").exists)
        XCTAssertFalse(element(app, "recital.playPause").exists, "Must not offer unrelated playback")
        XCTAssertFalse(element(app, "recital.progress").exists)
        XCTAssertFalse(element(app, "recital.score").exists)
        let hints = element(app, "recital.keyHints")
        XCTAssertTrue(hints.exists)
        XCTAssertFalse(hints.isEnabled)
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
        tap(lifeSize)
        let percent = element(app, "recital.scale")
        waitForScale(percent, percent: 100)
        for angle in ["琴键侧", "另一侧", "琴尾", "观众"] {
            selectAngle(app, angle)
            XCTAssertEqual(try scale(app), 100)
        }
        tap(lifeSize)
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
    func testLibrarySelectionDoesNotPlayOrImportAudio() {
        let app = launch()
        selectReference(app)
        let selected = element(app, "library.selectedTitle")
        guard let record = records(app).allElementsBoundByIndex.first(where: { $0.label == referenceTitle && $0.isHittable }) else {
            XCTFail("The selected reference record must be reachable")
            return
        }
        tap(record)
        assertLabel(selected, referenceTitle)
        for label in ["播放", "暂停", "导入音频"] {
            XCTAssertFalse(app.buttons[label].exists)
        }
        XCTAssertEqual(app.sliders.count, 0)
        let title = openRecital(app)
        XCTAssertEqual(title, referenceTitle)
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

    @MainActor
    func testReferenceShowsOnlyEssentialRecitalControls() {
        let app = launch()
        openReference(app)
        for id in ["recital.playPause", "recital.replay", "recital.progress", "recital.score",
                   "recital.lifeSize", "recital.viewpoint", "recital.keyHints", "recital.close"] {
            XCTAssertTrue(element(app, id).exists, "Missing essential control: \(id)")
        }
        for id in ["recital.programme", "recital.about", "recital.stageSettings", "recital.atmosphere",
                   "recital.rate.0.5×", "recital.rate.1×", "recital.mute", "recital.seek.start",
                   "recital.seek.end", "recital.seek.forward", "recital.seek.backward"] {
            XCTAssertFalse(element(app, id).exists, "Removed control remains: \(id)")
        }
        closeRecital(app, title: referenceTitle)
    }

    @MainActor
    func testPlayPauseResumeUsesAdvancingAndFrozenClock() {
        let app = launch()
        openReference(app)
        play(app)
        advance(app)
        pause(app)
        let clock = element(app, "recital.position")
        let frozen = clock.label
        let change = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", frozen), object: clock)
        change.isInverted = true
        XCTAssertEqual(XCTWaiter.wait(for: [change], timeout: 2), .completed)
        play(app)
        advance(app)
        closeRecital(app, title: referenceTitle)
    }

    @MainActor
    func testProgressAdvancesAndReplayRestartsPlayback() throws {
        let app = launch()
        openReference(app)
        let slider = element(app, "recital.progress")
        ready(slider)
        let initial = slider.value as? String
        play(app)
        advance(app)
        pause(app)
        XCTAssertGreaterThan(try position(app), 0)
        XCTAssertNotEqual(slider.value as? String, initial)
        tap(element(app, "recital.replay"))
        assertLabel(element(app, "recital.playPause"), "暂停")
        XCTAssertLessThan(try position(app), 12)
        advance(app)
        closeRecital(app, title: referenceTitle)
    }

    @MainActor
    func testScoreFollowsPlaybackAndCanBeClosedDuringPlayback() {
        let app = launch()
        openReference(app)
        tap(element(app, "recital.score"))
        let measure = element(app, "recital.scoreMeasure")
        XCTAssertTrue(measure.waitForExistence(timeout: 30))
        let first = measure.label
        tap(element(app, "recital.scoreClose"))
        play(app)
        advance(app)
        tap(element(app, "recital.score"))
        XCTAssertTrue(measure.waitForExistence(timeout: 30))
        let change = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", first), object: measure)
        XCTAssertEqual(XCTWaiter.wait(for: [change], timeout: 25), .completed)
        tap(element(app, "recital.scoreClose"))
        assertLabel(element(app, "recital.playPause"), "暂停")
        closeRecital(app, title: referenceTitle)
    }

    @MainActor
    func testKeyHintsAndViewpointsPreservePlayingAndScale() throws {
        let app = launch()
        openReference(app)
        let initialScale = try scale(app)
        let hints = element(app, "recital.keyHints")
        assertValue(hints, "关闭")
        tap(hints)
        assertValue(hints, "开启")
        play(app)
        advance(app)
        for angle in ["琴键侧", "另一侧", "琴尾", "观众"] {
            selectAngle(app, angle)
            XCTAssertEqual(try scale(app), initialScale)
            assertLabel(element(app, "recital.playPause"), "暂停")
        }
        tap(hints)
        assertValue(hints, "关闭")
        advance(app)
        closeRecital(app, title: referenceTitle)
    }

    @MainActor
    func testChangeSongOnlyThroughLibraryAfterClosingPlayback() throws {
        let app = launch()
        openReference(app)
        play(app)
        advance(app)
        XCTAssertFalse(element(app, "recital.programme").exists)
        closeRecital(app, title: referenceTitle)
        let other = try openUnarchived(app)
        XCTAssertFalse(element(app, "recital.playPause").exists)
        closeRecital(app, title: other)
        openReference(app)
        assertLabel(element(app, "recital.playPause"), "播放")
        XCTAssertEqual(try position(app), 0)
        closeRecital(app, title: referenceTitle)
    }

    @MainActor
    func testNaturalEndingAndReplayFromFinishedState() throws {
        let app = launch()
        openReference(app)
        play(app)
        // Exercise the entire real recording at its normal rate.
        assertLabel(element(app, "recital.playbackStatus"), "演奏结束", timeout: 225)
        assertLabel(element(app, "recital.playPause"), "播放")
        XCTAssertEqual(try position(app), 203)
        play(app)
        XCTAssertLessThan(try position(app), 12)
        advance(app)
        closeRecital(app, title: referenceTitle)
    }

    @MainActor
    func testClosingPlayingReferenceResetsTransportOnReopen() throws {
        let app = launch()
        openReference(app)
        play(app)
        advance(app)
        closeRecital(app, title: referenceTitle)
        openReference(app)
        assertLabel(element(app, "recital.playPause"), "播放")
        XCTAssertEqual(try position(app), 0)
        closeRecital(app, title: referenceTitle)
    }
}
