import XCTest
#if ROAMER_AUTOMATION
import CoreGraphics
import ImageIO
import RoamerAutomation
#endif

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
    // The archived performance lasts 199.6166569 s. The native sampler renders
    // through one second of silence, with a 30 s tail limit; the UI truncates seconds.
    private let referenceRenderedDuration = 200 ... 229

    @MainActor
    private func tap(_ item: XCUIElement, timeout: TimeInterval = 30) {
        ready(item, timeout: timeout)
        item.tap()
    }

    @MainActor
    private func stepSong(_ app: XCUIApplication, towardStart: Bool) -> String {
        let selected = element(app, "library.selectedTitle")
        XCTAssertTrue(selected.waitForExistence(timeout: 30))
        let previous = selected.label
        tap(element(app, towardStart ? "library.previousSong" : "library.nextSong"))
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@ AND label != ''", previous), object: selected)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 30), .completed, "Song selection did not change")
        return selected.label
    }

    @MainActor
    private func selectSong(_ app: XCUIApplication, title: String) {
        let selected = element(app, "library.selectedTitle")
        XCTAssertTrue(selected.waitForExistence(timeout: 30))
        if selected.label == title { return }
        tap(element(app, "library.chooseSong"))
        let song = app.buttons[title]
        XCTAssertTrue(song.waitForExistence(timeout: 30), "Missing score in the library picker: \(title)")
        XCTAssertEqual(song.label, title)
        XCTAssertTrue(song.wait(for: \.isEnabled, toEqual: true, timeout: 30))
        // XCTest attempts to scroll an offscreen list entry into view when tapping it.
        song.tap()
        assertLabel(selected, title)
    }

    @MainActor
    private func selectReference(_ app: XCUIApplication) {
        selectSong(app, title: referenceTitle)
    }

    @MainActor
    private func openReference(_ app: XCUIApplication) {
        selectReference(app)
        XCTAssertEqual(openRecital(app), referenceTitle)
        ready(element(app, "recital.playPause"), timeout: 90)
        let duration = element(app, "recital.duration").label
        XCTAssertTrue(referenceRenderedDuration.contains(seconds(from: duration) ?? -1),
                      "Unexpected rendered duration: \(duration)")
        XCTAssertEqual(element(app, "recital.position").label, "0:00")
        XCTAssertTrue(element(app, "recital.staticPreview").label.contains("人物动作尚未完成"))
        XCTAssertFalse(element(app, "recital.noArchive").exists)
    }

    @MainActor
    private func openUnarchived(_ app: XCUIApplication) throws -> String {
        let unarchivedTitle = "petzold-menuet-bwv-anh114"
        selectSong(app, title: unarchivedTitle)
        let title = openRecital(app)
        XCTAssertEqual(title, unarchivedTitle)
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

    private func seconds(from label: String) -> Int? {
        let parts = label.split(separator: ":")
        guard parts.count == 2, let minutes = Int(parts[0]), let seconds = Int(parts[1]),
              minutes >= 0, (0..<60).contains(seconds) else { return nil }
        return minutes * 60 + seconds
    }

    @MainActor
    private func position(_ app: XCUIApplication) throws -> Int {
        try XCTUnwrap(seconds(from: element(app, "recital.position").label))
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
    func testScoreFollowsPlaybackAndCanBeClosedDuringPlayback() throws {
        let app = launch()
        openReference(app)
        tap(element(app, "recital.score"))
        let measure = element(app, "recital.scoreMeasure")
        XCTAssertTrue(measure.waitForExistence(timeout: 30))
        let first = measure.label
        #if ROAMER_AUTOMATION
        try RoamerSession.withSession(appBundleID: "com.chiimagnus.HappyPianistAVP") { session in
            try capture("Notation before playback", with: session)
        }
        #endif
        tap(element(app, "recital.scoreClose"))
        play(app)
        advance(app)
        tap(element(app, "recital.score"))
        XCTAssertTrue(measure.waitForExistence(timeout: 30))
        let change = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", first), object: measure)
        XCTAssertEqual(XCTWaiter.wait(for: [change], timeout: 25), .completed)
        #if ROAMER_AUTOMATION
        try RoamerSession.withSession(appBundleID: "com.chiimagnus.HappyPianistAVP") { session in
            try capture("Notation during playback", with: session)
        }
        #endif
        tap(element(app, "recital.scoreClose"))
        assertLabel(element(app, "recital.playPause"), "暂停")
        closeRecital(app, title: referenceTitle)
    }

    #if ROAMER_AUTOMATION
    /// Calibrated for the reference stage at 100% physical scale on visionOS 27.2.
    /// These are absolute observer poses; every run requires visual review.
    private enum Viewpoint: String, CaseIterable {
        case fullStage, hands, overhead, pedals

        var pose: RoamerPose {
            switch self {
            case .fullStage: .init(x: -1.05, y: 0.55, z: 0.48, yawDegrees: -19, pitchDegrees: -7)
            case .hands: .init(x: -0.85, y: 0.85, z: -1.5, yawDegrees: -20, pitchDegrees: -23)
            case .overhead: .init(x: -0.85, y: 1.0, z: -1.38, yawDegrees: -18, pitchDegrees: -36)
            case .pedals: .init(x: -0.9, y: -0.35, z: -1.48, yawDegrees: -15, pitchDegrees: 3)
            }
        }
    }

    @MainActor
    private func openFullScaleReference(_ app: XCUIApplication) throws {
        openReference(app)
        if try scale(app) != 100 {
            tap(element(app, "recital.lifeSize"))
            waitForScale(element(app, "recital.scale"), percent: 100)
        }
        XCTAssertEqual(try scale(app), 100)
        XCTAssertEqual(try position(app), 0)
    }

    @MainActor
    private func capture(_ name: String, with session: RoamerSession) throws {
        let attachment = XCTAttachment(data: try session.captureScreenshot(), uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testRecitalViewpoints() throws {
        let app = launch()
        try openFullScaleReference(app)
        try RoamerSession.withSession(appBundleID: "com.chiimagnus.HappyPianistAVP") { session in
            XCTAssertGreaterThan(session.identity.pid, 0)
            try capture("Native before", with: session)
            for viewpoint in Viewpoint.allCases {
                try session.setHeadPose(viewpoint.pose)
                try capture(viewpoint.rawValue, with: session)
            }
            try session.handoff()
            try capture("Native after", with: session)
        }
        XCTAssertEqual(try scale(app), 100)
        XCTAssertEqual(try position(app), 0)
        XCTAssertEqual(element(app, "recital.title").label, referenceTitle)
        play(app)
        advance(app)
        pause(app)
        closeRecital(app, title: referenceTitle)
    }

    @MainActor
    func testImmediateReopenSurvivesPreviousWindowDisappearance() throws {
        let app = launch()
        selectReference(app)
        XCTAssertEqual(openRecital(app), referenceTitle)
        ready(element(app, "recital.playPause"), timeout: 90)
        try RoamerSession.withSession(appBundleID: "com.chiimagnus.HappyPianistAVP") { session in
            XCTAssertGreaterThan(session.identity.pid, 0)
            let close = element(app, "recital.close")
            ready(close)
            attachCapture(try session.observe(), name: "Before immediate reopen")

            // Send the second action without waiting for the old scene or view to finish closing.
            close.tap()
            element(app, "library.recital").tap()

            assertLabel(element(app, "recital.title"), referenceTitle)
            XCTAssertTrue(element(app, "library.recital").waitForNonExistence(timeout: 30))
            ready(element(app, "recital.playPause"), timeout: 90)
            XCTAssertEqual(try position(app), 0)
            play(app)
            advance(app)
            pause(app)
            XCTAssertEqual(element(app, "recital.title").label, referenceTitle)
            XCTAssertFalse(element(app, "library.recital").exists)
            attachCapture(try session.observe(), name: "Reopened recital after playback")
            closeRecital(app, title: referenceTitle)
            attachCapture(try session.observe(), name: "Library after immediate reopen")
            try session.handoff()
        }
    }

    @MainActor
    private func attachCapture(_ capture: RoamerCapture, name: String) {
        for (data, type, suffix) in [(capture.manifestData, "public.json", "manifest"),
                                     (capture.screenshotPNG, "public.png", "screenshot")] {
            let attachment = XCTAttachment(data: data, uniformTypeIdentifier: type)
            attachment.name = name + " " + suffix + " " + capture.directoryName
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    /// Locate the native Slider's bright fill and inset dark rail in the current
    /// original PNG. The search region is calibrated to this test's native-view
    /// control panel, not converted from any AX frame. A different layout fails.
    private func progressDrag(in png: Data, fraction: Double) throws -> (RoamerPixel, RoamerPixel) {
        let source = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(image.width, 3840)
        XCTAssertEqual(image.height, 2160)
        let region = CGRect(x: 1650, y: 1450, width: 750, height: 350)
        let crop = try XCTUnwrap(image.cropping(to: region))
        let width = crop.width, height = crop.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let read = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(crop, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        XCTAssertTrue(read)
        func light(_ x: Int, _ y: Int) -> Double {
            let i = (y * width + x) * 4
            return (Double(bytes[i]) + Double(bytes[i+1]) + Double(bytes[i+2])) / 3
        }
        var mask = (0..<(width * height)).map { light($0 % width, $0 / width) > 185 }
        var candidates: [(RoamerPixel, RoamerPixel)] = []
        for index in mask.indices where mask[index] {
            mask[index] = false
            var stack = [index], count = 0
            var left = index % width, right = left, top = index / width, bottom = top
            while let i = stack.popLast() {
                let x = i % width, y = i / width
                count += 1
                left = min(left, x); right = max(right, x)
                top = min(top, y); bottom = max(bottom, y)
                for next in [x > 0 ? i - 1 : -1, x < width - 1 ? i + 1 : -1,
                             y > 0 ? i - width : -1, y < height - 1 ? i + width : -1] {
                    if next >= 0 && mask[next] { mask[next] = false; stack.append(next) }
                }
            }
            let diameter = bottom - top + 1, filled = right - left + 1, y = (top + bottom) / 2
            guard (35...75).contains(diameter), filled >= diameter * 4 / 5,
                  filled < 330, count > filled * diameter / 2,
                  y > diameter, y + diameter < height, right + diameter < width else { continue }
            // The rail is darker than the surrounding glass both above and below.
            let sampleY = diameter * 3 / 4
            var railEnd = right + diameter / 3
            while railEnd < width - 1 {
                let background = (light(railEnd, y - sampleY) + light(railEnd, y + sampleY)) / 2
                if light(railEnd, y) + 5 > background { break }
                railEnd += 1
            }
            let length = railEnd - left
            guard length > diameter * 6, length < diameter * 11, railEnd - right > diameter else { continue }
            let start = RoamerPixel(x: region.minX + Double(right - diameter / 2), y: region.minY + Double(y))
            let end = RoamerPixel(x: region.minX + Double(left) + Double(length) * fraction, y: region.minY + Double(y))
            candidates.append((start, end))
        }
        XCTAssertEqual(candidates.count, 1, "Expected one actual native slider in the calibrated screenshot region")
        return try XCTUnwrap(candidates.first)
    }

    @MainActor
    func testRecitalSpatial() throws {
        let app = launch()
        try openFullScaleReference(app)
        try RoamerSession.withSession(appBundleID: "com.chiimagnus.HappyPianistAVP") { session in
            let before = try session.observe()
            attachCapture(before, name: "native before drag")
            let (from, to) = try progressDrag(in: before.screenshotPNG, fraction: 0.60)
            try session.perform(.drag(from: from, to: to, durationMilliseconds: 700))
            try capture("native after drag", with: session)
            let clock = element(app, "recital.position")
            let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", "0:00"), object: clock)
            XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 15), .completed)
            let positionAfterDrag = try position(app)
            XCTAssertGreaterThan(positionAfterDrag, 5)
            XCTAssertLessThan(positionAfterDrag, try XCTUnwrap(seconds(from: element(app, "recital.duration").label)))
            assertLabel(element(app, "recital.playPause"), "播放")
            let ax = try before.decodeManifest(RoamerObservation.self)
            XCTAssertEqual(ax.pid, session.identity.pid)
            XCTAssertFalse(ax.capturesAreAtomic)
            try session.waitForAccessibility(timeoutSeconds: 15)
            let after = try session.observe()
            attachCapture(after, name: "AX after drag")
            let observed = try after.decodeManifest(RoamerObservation.self)
            XCTAssertEqual(observed.accessibility.status, .available, observed.accessibility.error ?? "")
            let nodes = try XCTUnwrap(observed.accessibility.nodes)
            XCTAssertTrue(nodes.contains { $0.label.value == referenceTitle })
            let sliderValue = try XCTUnwrap(nodes.first { $0.label.value == "播放位置" }?.value.value)
            let observedPosition = try XCTUnwrap(Double(sliderValue))
            XCTAssertLessThan(abs(observedPosition - Double(positionAfterDrag)), 1)
            try session.setHeadPose(Viewpoint.fullStage.pose)
            let scene = try session.captureScene()
            attachCapture(scene, name: "full stage scene")
            let snapshot = try scene.decodeManifest(RoamerScene.self)
            XCTAssertTrue(snapshot.debuggerDetached)
            XCTAssertFalse(snapshot.capturesAreAtomic)
            XCTAssertEqual(snapshot.pid, session.identity.pid)
            let entities = snapshot.scenes.flatMap(\.entities)
            XCTAssertTrue(entities.contains { $0.name == "RecitalStaticStage" })
            XCTAssertTrue(entities.contains { $0.name == "piano" })
            XCTAssertTrue(entities.contains { $0.localModelBounds != nil })
            XCTAssertTrue(entities.allSatisfy { $0.referenceTransformColumns.count == 4 })
            try session.handoff()
            XCTAssertEqual(try scale(app), 100)
            XCTAssertEqual(try position(app), positionAfterDrag)
            let playNode = try XCTUnwrap(nodes.first { $0.label.value == "播放" })
            try session.press(nodeID: playNode.id)
            assertLabel(element(app, "recital.playPause"), "暂停")
            advance(app)
            pause(app)
        }
        closeRecital(app, title: referenceTitle)
    }

    private struct RecordingEvidence: Codable {
        let viewpoint: String
        let pose: RoamerPose
        let referenceTitle: String
        let referenceWindowStart: Double
        let referenceWindowEnd: Double
        let clockBeforeStart: Int
        let clockWhenReady: Int
        let clockAfterCollection: Int
        let recording: RoamerRecordingReceipt
    }

    @MainActor
    func testRecitalRecording() throws {
        let app = launch()
        try openFullScaleReference(app)
        let options = RoamerRecordingOptions(maximumWidth: 1920, maximumHeight: 1080,
                                             framesPerSecond: 30, averageBitRate: 6_000_000,
                                             codec: .h264, keepRaw: true)
        let clock = element(app, "recital.position")
        // Preserve pre/post-roll in the original media. The host verifier
        // identifies the same 16...24 s score interval in every take from PCM.
        let duration = 12.0
        try RoamerSession.withSession(appBundleID: "com.chiimagnus.HappyPianistAVP") { session in
            for viewpoint in Viewpoint.allCases {
                // The native replay button is the actual playback reset, not a
                // synthetic clock or a test-only App control. Reset the camera
                // before sending native XCTest input.
                try session.handoff()
                if element(app, "recital.playPause").label == "暂停" { pause(app) }
                tap(element(app, "recital.replay"))
                assertLabel(element(app, "recital.playPause"), "暂停")
                XCTAssertLessThan(try position(app), 6)
                try session.setHeadPose(viewpoint.pose)
                try capture(viewpoint.rawValue + " before recording", with: session)
                // Whole-second UI positions bracket the actual audio origin.
                // The recordings' PCM data provides independent alignment.
                assertLabel(clock, "0:12", timeout: 20)
                let before = try position(app)
                XCTAssertTrue((12...13).contains(before))
                try session.startRecording(durationSeconds: duration, options: options)
                let ready = try position(app)
                XCTAssertTrue((before...(before + 4)).contains(ready))
                let result = try session.waitForRecording(timeoutSeconds: 45)
                let after = try position(app)
                XCTAssertEqual(result.durationSeconds, duration, accuracy: 0.001)
                XCTAssertGreaterThanOrEqual(after, before + Int(duration) - 1)
                let evidence = RecordingEvidence(viewpoint: viewpoint.rawValue, pose: viewpoint.pose,
                                                 referenceTitle: referenceTitle,
                                                 referenceWindowStart: 16, referenceWindowEnd: 24,
                                                 clockBeforeStart: before, clockWhenReady: ready,
                                                 clockAfterCollection: after, recording: result)
                let attachment = XCTAttachment(data: try JSONEncoder().encode(evidence),
                                               uniformTypeIdentifier: "public.json")
                attachment.name = viewpoint.rawValue + " recording"
                attachment.lifetime = .keepAlways
                add(attachment)
            }
            try session.handoff()
            try capture("Native after recording", with: session)
            pause(app)
            XCTAssertEqual(try scale(app), 100)
            XCTAssertEqual(element(app, "recital.title").label, referenceTitle)
        }
        closeRecital(app, title: referenceTitle)
    }
    #else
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
        for id in ["recital.keyHints", "recital.noteBeams"] {
            let toggle = element(app, id)
            XCTAssertTrue(toggle.exists)
            XCTAssertFalse(toggle.isEnabled)
        }
        closeRecital(app, title: title)
    }

    @MainActor
    func testSizeModesRestorePhysicalScale() throws {
        let app = launch()
        let title = openRecital(app)
        let initialScale = try scale(app)
        let lifeSize = element(app, "recital.lifeSize")
        tap(lifeSize)
        let percent = element(app, "recital.scale")
        waitForScale(percent, percent: 100)
        XCTAssertEqual(try scale(app), 100)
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
    func testLibraryHasNoDiagnosticsMenu() {
        let app = launch()
        ready(element(app, "library.recital"))
        XCTAssertFalse(element(app, "library.diagnostics").exists)
        XCTAssertTrue(element(app, "library.stagePreview").waitForExistence(timeout: 30))
    }

    @MainActor
    func testDeleteConfirmationHidesStageAndCancels() {
        let app = launch()
        let next = element(app, "library.nextSong")
        XCTAssertTrue(next.waitForExistence(timeout: 30))
        // Imported scores follow bundled scores in the actual library.
        while next.isEnabled {
            _ = stepSong(app, towardStart: false)
        }
        let title = element(app, "library.selectedTitle").label
        let preview = element(app, "library.stagePreview")
        XCTAssertTrue(preview.waitForExistence(timeout: 60))
        assertValue(preview, "已加载")
        tap(element(app, "library.chooseSong"))
        tap(element(app, "library.delete"))
        let confirmation = app.alerts["删除曲目？"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 30))
        tap(confirmation.buttons["取消"])
        XCTAssertTrue(confirmation.waitForNonExistence(timeout: 30))
        XCTAssertTrue(preview.waitForExistence(timeout: 30))
        assertValue(preview, "已加载")
        assertLabel(element(app, "library.selectedTitle"), title)
    }

    @MainActor
    func testLibraryOffersRecitalWithoutPracticeEntryPoints() {
        let app = launch()
        ready(element(app, "library.recital"))
        XCTAssertFalse(element(app, "library.practice").exists)
        XCTAssertFalse(element(app, "library.practiceProgress").exists)
        XCTAssertFalse(element(app, "library.practiceProgressPanel").exists)
    }

    @MainActor
    func testLibrarySelectionDoesNotPlayOrImportAudio() throws {
        let app = launch()
        selectReference(app)
        let selected = element(app, "library.selectedTitle")
        let preview = element(app, "library.stagePreview")
        XCTAssertTrue(preview.waitForExistence(timeout: 60))
        let loadedPrefix = "已加载 · "
        let previewReady = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value BEGINSWITH %@ AND value != %@", loadedPrefix, loadedPrefix),
            object: preview)
        XCTAssertEqual(XCTWaiter.wait(for: [previewReady], timeout: 60), .completed)
        let loadedPreviewValue = try XCTUnwrap(preview.value as? String)
        XCTAssertTrue(element(app, "library.import").exists)
        XCTAssertTrue(element(app, "library.chooseSong").exists)
        XCTAssertFalse(element(app, "library.previousSong").isEnabled)
        let next = stepSong(app, towardStart: false)
        XCTAssertNotEqual(next, referenceTitle)
        XCTAssertEqual(preview.value as? String, loadedPreviewValue)
        XCTAssertEqual(stepSong(app, towardStart: true), referenceTitle)
        assertLabel(selected, referenceTitle)
        XCTAssertFalse(element(app, "library.previousSong").isEnabled)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "library.record.")).count, 0)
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
    func testSelectedSongChangesRecitalTitle() throws {
        let app = launch()
        selectReference(app)
        let title = stepSong(app, towardStart: false)
        XCTAssertNotEqual(title, referenceTitle)
        XCTAssertEqual(openRecital(app), title)
        closeRecital(app, title: title)
    }

    @MainActor
    func testReferenceShowsOnlyEssentialRecitalControls() {
        let app = launch()
        openReference(app)
        for id in ["recital.playPause", "recital.replay", "recital.progress", "recital.score",
                   "recital.lifeSize", "recital.keyHints", "recital.noteBeams", "recital.close"] {
            XCTAssertTrue(element(app, id).exists, "Missing essential control: \(id)")
        }
        for id in ["recital.programme", "recital.about", "recital.stageSettings", "recital.atmosphere",
                   "recital.rate.0.5×", "recital.rate.1×", "recital.mute", "recital.seek.start",
                   "recital.seek.end", "recital.seek.forward", "recital.seek.backward", "recital.viewpoint",
                   "recital.angle.观众", "recital.angle.琴键侧", "recital.angle.另一侧", "recital.angle.琴尾"] {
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
    func testNoteBeamsPersistAcrossRecitalsIndependentlyOfKeyHints() throws {
        let app = launch()
        selectReference(app)
        let title = openRecital(app)
        let beams = element(app, "recital.noteBeams")
        let hints = element(app, "recital.keyHints")
        ready(beams, timeout: 90)
        let original = try XCTUnwrap(beams.value as? String)
        let changed = original == "开启" ? "关闭" : "开启"
        assertValue(hints, "关闭")
        tap(beams)
        assertValue(beams, changed)
        assertValue(hints, "关闭")
        tap(hints)
        assertValue(hints, "开启")
        assertValue(beams, changed)
        closeRecital(app, title: title)

        XCTAssertEqual(openRecital(app), title)
        ready(beams, timeout: 90)
        assertValue(beams, changed)
        tap(beams)
        assertValue(beams, original)
        closeRecital(app, title: title)
    }

    @MainActor
    func testKeyHintsPreservePlayingAndScale() throws {
        let app = launch()
        openReference(app)
        let initialScale = try scale(app)
        let hints = element(app, "recital.keyHints")
        assertValue(hints, "关闭")
        tap(hints)
        assertValue(hints, "开启")
        play(app)
        advance(app)
        XCTAssertEqual(try scale(app), initialScale)
        assertLabel(element(app, "recital.playPause"), "暂停")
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
        XCTAssertEqual(try position(app), try XCTUnwrap(seconds(from: element(app, "recital.duration").label)))
        play(app)
        XCTAssertLessThan(try position(app), 12)
        advance(app)
        closeRecital(app, title: referenceTitle)
    }

    @MainActor
    func testClosingPlayingReferenceResetsTransportOnReopen() throws {
        let app = launch()
        let start = ProcessInfo.processInfo.systemUptime
        var trace: [String] = []
        func mark(_ name: String, position: Int? = nil) {
            let elapsed = ProcessInfo.processInfo.systemUptime - start
            let row = "HP_T6_UI \(name) uptime=\(start + elapsed) elapsed=\(elapsed) position=\(position.map { String($0) } ?? "-")"
            trace.append(row)
            XCTContext.runActivity(named: row) { _ in }
        }
        defer {
            let attachment = XCTAttachment(string: trace.joined(separator: "\n"))
            attachment.name = "HP-T6-close-reopen-boundaries"
            attachment.lifetime = .keepAlways
            add(attachment)
        }

        func awaitClockPastLeadIn(_ phase: String) throws -> Int {
            // The score has a 1 s lead-in. A clock at >=3 s proves transport progress, not sound.
            let began = ProcessInfo.processInfo.systemUptime
            let deadline = began + 15
            var last = "<no AX sample>"
            var inBudgetPosition: Int?
            while true {
                let queryStart = ProcessInfo.processInfo.systemUptime
                guard queryStart < deadline else { break }
                let raw = app.staticTexts["recital.position"].label
                let received = ProcessInfo.processInfo.systemUptime
                last = "raw=\(String(reflecting: raw)) uptime=\(received) elapsed=\(received - began) ax=\(received - queryStart)"
                XCTContext.runActivity(named: "HP_T6_AX \(phase) \(last)") { _ in }
                // AX reads are synchronous. Keep a late observation, but do not count it as a pass.
                guard received <= deadline else { break }
                if raw.range(of: #"^[0-9]+:[0-5][0-9]$"#, options: .regularExpression) != nil {
                    let parts = raw.split(separator: ":").compactMap { Int($0) }
                    if parts.count == 2 {
                        let value = parts[0] * 60 + parts[1]
                        if value >= 3 { inBudgetPosition = value; break }
                    }
                }
                let remaining = deadline - ProcessInfo.processInfo.systemUptime
                if remaining > 0 { Thread.sleep(forTimeInterval: min(0.25, remaining)) }
            }
            return try XCTUnwrap(inBudgetPosition, "\(phase): no fresh playback position ≥3 s within 15 s; last: \(last)")
        }

        selectReference(app)
        mark("first-open-request")
        openReference(app)
        XCTAssertEqual(try position(app), 0)
        mark("first-ready", position: 0)
        mark("first-play-request")
        play(app)
        mark("first-clock-advanced", position: try awaitClockPastLeadIn("first"))

        mark("close-playing-request", position: try position(app))
        closeRecital(app, title: referenceTitle)
        mark("library-ready")
        mark("reopen-request")
        openReference(app)
        assertLabel(element(app, "recital.playPause"), "播放")
        XCTAssertEqual(try position(app), 0)
        mark("reopen-ready", position: 0)
        mark("second-play-request")
        play(app)
        mark("second-clock-advanced", position: try awaitClockPastLeadIn("second"))
        closeRecital(app, title: referenceTitle)
        mark("final-library-ready")
    }
    #endif
}
