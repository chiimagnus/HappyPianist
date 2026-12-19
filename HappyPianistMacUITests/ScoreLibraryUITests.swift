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
        let actions = window.descendants(matching: .any).matching(identifier: "library.folderActions").firstMatch
        XCTAssertTrue(actions.wait(for: \.isEnabled, toEqual: true, timeout: 15))
        actions.click()
        let chooseFolder = isolatedApp.menuItems.matching(identifier: "library.chooseFolderMenuItem").firstMatch
        XCTAssertTrue(chooseFolder.waitForExistence(timeout: 10))
        XCTAssertFalse(isolatedApp.menuItems["导入曲谱…"].exists)
        XCTAssertFalse(isolatedApp.menuItems["添加演奏版本…"].exists)
        chooseFolder.click()
        let sheet = window.sheets.firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 10))

        // The test uses the system chooser, not a defaults override or a fixture path injected into the app.
        isolatedApp.typeKey("g", modifierFlags: [.command, .shift])
        isolatedApp.typeKey("a", modifierFlags: .command)
        isolatedApp.typeText(fixture.resolvingSymlinksInPath().path)
        isolatedApp.typeKey(.return, modifierFlags: [])
        let confirmation = sheet.buttons.matching(NSPredicate(format: "label IN %@",
            ["Open", "Choose", "Select", "打开", "选取", "选择"])).firstMatch
        XCTAssertTrue(confirmation.wait(for: \.isEnabled, toEqual: true, timeout: 10))
        confirmation.click()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 10))

        let row = window.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label == %@",
            "library.song.", title)).firstMatch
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

        if let legacyCopiesBefore, let legacyCopiesAfter = try legacyCopyNamesIfReadable() {
            XCTAssertEqual(legacyCopiesBefore, legacyCopiesAfter)
        }
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: fixture.path), [score.lastPathComponent])
        XCTAssertEqual(try Data(contentsOf: score), Data(Self.musicXML.utf8))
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
