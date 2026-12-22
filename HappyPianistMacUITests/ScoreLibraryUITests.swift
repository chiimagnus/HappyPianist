import XCTest

@MainActor
final class ScoreLibraryUITests: XCTestCase {
    private let bundleID = "com.chiimagnus.HappyPianistMac.UIAcceptance"

    func testLibraryShortcutLinksOriginalThroughSystemPickerAndRestoresAfterRelaunch() throws {
        continueAfterFailure = false
        let fm = FileManager.default
        let fixture = fm.temporaryDirectory.appending(path: "HP-LibraryUI-" + UUID().uuidString, directoryHint: .isDirectory)
        try fm.createDirectory(at: fixture, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: fixture) }
        let title = fixture.lastPathComponent
        let score = fixture.appending(path: title + ".musicxml")
        try Data(Self.musicXML.utf8).write(to: score)

        let app = XCUIApplication(bundleIdentifier: bundleID)
        let isolatedApp = try XCTUnwrap(app.state == .notRunning ? app : nil, "Do not attach to a running test app")
        isolatedApp.launchArguments = ["-AppleLanguages", "(en)", "-ApplePersistenceIgnoreState", "YES"]
        isolatedApp.launch()
        defer { isolatedApp.terminate() }

        XCTAssertFalse(isolatedApp.windows["曲谱资源库"].exists)
        let window = openLibrary(in: isolatedApp)
        let legacyCopiesBefore = try legacyCopyNamesIfReadable()
        chooseFixture(fixture, in: window, app: isolatedApp)
        let row = songRow(title, in: window)
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        row.click()
        let preview = window.descendants(matching: .any).matching(identifier: "library.scorePreview").firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 30))

        let play = window.buttons.matching(identifier: "library.recital").firstMatch
        XCTAssertTrue(play.wait(for: \.isEnabled, toEqual: true, timeout: 30))
        play.click()
        let stage = isolatedApp.windows["Happy Pianist"]
        let playPause = stage.buttons["播放"].firstMatch
        XCTAssertTrue(playPause.wait(for: \.isEnabled, toEqual: true, timeout: 30))
        XCTAssertFalse(stage.buttons["暂停"].exists)

        // The picker is never opened again. Reopening both windows must retain the linked folder and score.
        isolatedApp.terminate()
        isolatedApp.launch()
        let reopened = openLibrary(in: isolatedApp)
        let selection = reopened.descendants(matching: .any).matching(identifier: "library.selectedTitle").firstMatch
        XCTAssertTrue(selection.wait(for: \.label, toEqual: title, timeout: 30))
        XCTAssertTrue(reopened.descendants(matching: .any).matching(identifier: "library.scorePreview")
            .firstMatch.waitForExistence(timeout: 30))

        let replacement = fm.temporaryDirectory.appending(path: "HP-LibraryUI-" + UUID().uuidString, directoryHint: .isDirectory)
        try fm.createDirectory(at: replacement, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: replacement) }
        let replacementTitle = replacement.lastPathComponent
        let replacementScore = replacement.appending(path: replacementTitle + ".musicxml")
        try Data(Self.musicXML.utf8).write(to: replacementScore)
        chooseFixture(replacement, in: reopened, app: isolatedApp)
        XCTAssertTrue(songRow(replacementTitle, in: reopened).waitForExistence(timeout: 30))
        XCTAssertFalse(songRow(title, in: reopened).exists)

        isolatedApp.terminate()
        isolatedApp.launch()
        let restoredReplacement = openLibrary(in: isolatedApp)
        XCTAssertTrue(songRow(replacementTitle, in: restoredReplacement).waitForExistence(timeout: 30))
        XCTAssertFalse(songRow(title, in: restoredReplacement).exists)
        XCTAssertEqual(try Data(contentsOf: replacementScore), Data(Self.musicXML.utf8))

        if let legacyCopiesBefore, let legacyCopiesAfter = try legacyCopyNamesIfReadable() {
            XCTAssertEqual(legacyCopiesBefore, legacyCopiesAfter)
        }
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: fixture.path), [score.lastPathComponent])
        XCTAssertEqual(try Data(contentsOf: score), Data(Self.musicXML.utf8))
    }

    func testScoreMenuDoesNotContainABundledDemo() throws {
        let app = XCUIApplication(bundleIdentifier: bundleID)
        XCTAssertEqual(app.state, .notRunning)
        app.launch()
        defer { app.terminate() }

        let scores = app.menuBars.menuBarItems["曲谱"]
        XCTAssertTrue(scores.waitForExistence(timeout: 10))
        scores.click()
        XCTAssertTrue(scores.menuItems["曲谱资源库…"].exists)
        XCTAssertFalse(scores.menuItems["载入演奏预览"].exists)
        XCTAssertFalse(scores.menuItems["载入双手 Demo"].exists)
    }

    func testModelMenuSwitchesBetweenConfiguredModels() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let alternateTitle = environment["HAPPYPIANIST_TEST_ALTERNATE_MODEL_TITLE"] else {
            throw XCTSkip("Configure and specify a model without a head camera.")
        }
        let primaryTitle = environment["HAPPYPIANIST_TEST_PRIMARY_MODEL_TITLE"] ?? "林秋"
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier: bundleID)
        XCTAssertEqual(app.state, .notRunning)
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES"]
        app.launch()
        defer { app.terminate() }

        let stage = app.windows["Happy Pianist"]
        let viewpoint = stage.descendants(matching: .any).matching(identifier: "recital.viewpoint").firstMatch
        XCTAssertTrue(viewpoint.waitForExistence(timeout: 30))

        let firstPerson = NSPredicate(format: "value == %@", "第一人称")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: firstPerson, object: viewpoint)], timeout: 10),
                       .completed)
        XCTAssertFalse(app.menuBars.menuBarItems["人物"].exists)
        let models = app.menuBars.menuBarItems["模型"]
        XCTAssertTrue(models.waitForExistence(timeout: 10))
        models.click()
        let alternate = models.menuItems[alternateTitle]
        XCTAssertTrue(alternate.wait(for: \.isEnabled, toEqual: true, timeout: 10))
        XCTAssertTrue(models.menuItems[primaryTitle].exists)
        XCTAssertTrue(models.menuItems["显示骨架"].exists)
        alternate.click()
        let audience = NSPredicate(format: "value == %@", "观众视角")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: audience, object: viewpoint)], timeout: 30),
                       .completed)
        let screenshot = XCTAttachment(screenshot: stage.screenshot())
        screenshot.name = "配置模型·\(alternateTitle)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    private func chooseFixture(_ folder: URL, in window: XCUIElement, app: XCUIApplication) {
        let actions = window.descendants(matching: .any).matching(identifier: "library.folderActions").firstMatch
        XCTAssertTrue(actions.wait(for: \.isEnabled, toEqual: true, timeout: 15))
        actions.click()
        let chooseFolder = app.menuItems.matching(identifier: "library.chooseFolderMenuItem").firstMatch
        XCTAssertTrue(chooseFolder.waitForExistence(timeout: 10))
        XCTAssertFalse(app.menuItems["导入曲谱…"].exists)
        XCTAssertFalse(app.menuItems["添加演奏版本…"].exists)
        chooseFolder.click()
        let sheet = window.sheets.firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 10))

        // The test uses the system chooser, not a defaults override or an injected fixture path.
        app.typeKey("g", modifierFlags: [.command, .shift])
        app.typeKey("a", modifierFlags: .command)
        app.typeText(folder.resolvingSymlinksInPath().path)
        app.typeKey(.return, modifierFlags: [])
        let confirmation = sheet.buttons.matching(NSPredicate(format: "label IN %@",
            ["Open", "Choose", "Select", "打开", "选取", "选择"])).firstMatch
        XCTAssertTrue(confirmation.wait(for: \.isEnabled, toEqual: true, timeout: 10))
        confirmation.click()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 10))
    }

    private func songRow(_ title: String, in window: XCUIElement) -> XCUIElement {
        window.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label == %@",
            "library.song.", title)).firstMatch
    }

    private func openLibrary(in app: XCUIApplication) -> XCUIElement {
        app.typeKey("l", modifierFlags: [.command, .shift])
        let window = app.windows["曲谱资源库"]
        XCTAssertTrue(window.waitForExistence(timeout: 15))
        return window
    }

    private func legacyCopyNamesIfReadable() throws -> [String]? {
        let fm = FileManager.default
        let documents = fm.homeDirectoryForCurrentUser
            .appending(path: "Library/Containers/\(bundleID)/Data/Documents", directoryHint: .isDirectory)
        // A runner denied inspection can still test authorized reopening and original-file integrity.
        guard fm.isReadableFile(atPath: documents.path) else { return nil }
        let oldLibrary = documents.appending(path: "SongLibrary", directoryHint: .isDirectory)
        guard fm.fileExists(atPath: oldLibrary.path) else { return [] }
        return try fm.subpathsOfDirectory(atPath: oldLibrary.path).sorted()
    }

    private static let musicXML = """
    <?xml version="1.0" encoding="UTF-8"?>
    <score-partwise version="4.0">
      <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
      <part id="P1">
        <measure number="1">
          <attributes>
            <divisions>1</divisions><key><fifths>0</fifths></key>
            <time><beats>4</beats><beat-type>4</beat-type></time>
            <clef><sign>G</sign><line>2</line></clef>
          </attributes>
          <note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>whole</type></note>
        </measure>
      </part>
    </score-partwise>
    """
}
