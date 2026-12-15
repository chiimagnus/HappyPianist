import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import MusicCore
import MusicXML
import NotationRasterTestSupport
import PianoPerformance
import ScorePerformance
@testable import PianoNotation
@testable import ScorePreparation
import SwiftUI
import Testing

/// Real product preparation and both native surfaces; all inputs are self-contained.
@Suite(.serialized) @MainActor
struct GrandStaffConditionalTechnicalIntegrationTests {
    private struct Observation {
        let source: MusicXMLScore
        let written: PreparedWrittenScore
        let performance: PreparedScorePerformance
        let prepared: GrandStaffNotationLayoutService.Prepared
        let hands: [ScoreSourceNoteID: ScoreHandAssignment]
        let presentation: GrandStaffNotationPresentation
        let scroll: NotationRasterInk
        let paperRed: Int
        let paperHash: String
    }

    private func snapshot(_ xml: String, name: String, lineSpacing: Double = 16) async throws -> Observation {
        let env = ProcessInfo.processInfo.environment
        let exportDirectory = env["HAPPYPIANIST_TECHNICAL_EVIDENCE"]
        let directory = exportDirectory.map { URL(fileURLWithPath: $0) }
            ?? notationTestTemporaryDirectory.appendingPathComponent("ConditionalTechnical-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { if exportDirectory == nil { try? FileManager.default.removeItem(at: directory) } }
        let inputURL = directory.appendingPathComponent(name + ".musicxml")
        let bytes = Data(xml.utf8)
        try bytes.write(to: inputURL)
        let service = ScorePreparationService()
        let source = try await service.readScore(from: inputURL)
        let songID = UUID(uuidString: "36F52316-3196-4FA6-8EBB-E1F8C734A5DC")!
        let written = try await service.prepareWritten(songID: songID, parsedScore: source)
        let input = try await service.preparePerformanceSource(
            songID: songID, parsedScore: source, options: .referencePlayback)
        let hands = PianoHandRouter().assignments(for: input.handRoutingInput)
        let facts = try input.preparePerformance(handAssignments: hands)
        let performance = try facts.project(performancePlan: facts.performancePlan)
        #expect(source.source?.originalData == bytes)
        #expect(written.sourceScore.source?.originalData == bytes)
        #expect(performance.scoreContext.sourceScore.source?.originalData == bytes)
        #expect(performance.writtenNotationProjection.sourceNotes == written.notationProjection.sourceNotes)

        let timeline = try #require(written.attributeTimeline)
        let prepared = GrandStaffNotationLayoutService().prepare(input: .init(
            projection: written.notationProjection, measureSpans: written.measureSpans))
        let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
            size: .init(width: 1200, height: 800), lineSpacing: lineSpacing, prepared: prepared,
            overlay: .empty, context: .init(attributeTimeline: timeline, atTick: 0),
            focusedHand: nil, scrollTick: 0)
        let scroll = try notationRasterInk(presentation,
            exportURL: exportDirectory != nil ? directory.appendingPathComponent(name + "-scroll.png") : nil)
        let pages = try await GrandStaffScorePaperRenderer.openingPages(
            projection: written.notationProjection, measureSpans: written.measureSpans,
            attributeTimeline: timeline, title: "Original piano study",
            composer: "", size: .init(width: 1200, height: 1400), maximumPages: 1)
        let paper = try #require(pages.first)
        let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        let bitmap = try #require(CGContext(data: nil, width: paper.width, height: paper.height,
            bitsPerComponent: 8, bytesPerRow: paper.width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info))
        bitmap.draw(paper, in: CGRect(x: 0, y: 0, width: paper.width, height: paper.height))
        let raw = UnsafeRawBufferPointer(start: try #require(bitmap.data), count: paper.width * paper.height * 4)
        let paperRed = notationPixelMatches(raw, width: paper.width, height: paper.height,
            predicate: VectorPixelRedDominant).count
        let paperHash = notationRasterSHA256(raw)
        if exportDirectory != nil {
            let destination = try #require(CGImageDestinationCreateWithURL(
                directory.appendingPathComponent(name + "-paper.png") as CFURL,
                "public.png" as CFString, 1, nil))
            CGImageDestinationAddImage(destination, paper, nil)
            #expect(CGImageDestinationFinalize(destination))
            let typedNotations = source.notes.flatMap(\.performanceNotations)
            let record: [String: Any] = [
                "input": inputURL.path,
                "inputSHA256": SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined(),
                "sourceNoteCount": source.notes.count,
                "sourceIDs": source.notes.map { String(describing: $0.sourceID) },
                "sourceWrittenPitches": source.notes.map { String(describing: $0.writtenPitch) },
                "typedNotationKinds": typedNotations.map(\.rawElementToken),
                "typedPointCount": typedNotations.filter { $0.pointContent != nil }.count,
                "sourceNoteHeadTokens": source.notes.map { $0.noteheadToken ?? "(absent)" },
                "projectionSourceCount": written.notationProjection.sourceNotes.count,
                "projectionWrittenPitches": written.notationProjection.sourceNotes.map { String(describing: $0.writtenPitch) },
                "projectionMarkCount": written.notationProjection.marks.count,
                "projectionPointCount": written.notationProjection.marks.compactMap(\.writtenPoint).count,
                "fallbacks": written.notationProjection.fallbacks.map { String(describing: $0) },
                "symbolFailures": prepared.symbolFailures.mapValues { String(describing: $0) },
                "pointOwners": written.notationProjection.marks.compactMap { $0.writtenPoint.map { String(describing: $0.owner) } },
                "sourceOrdinals": written.notationProjection.marks.compactMap { $0.writtenPoint?.sourceElementOrdinal },
                "layoutItemCount": presentation.notationLayout.items.count,
                "scrollRedPixels": scroll.red, "paperRedPixels": paperRed,
                "scrollRawSHA256": scroll.hash, "paperRawSHA256": paperHash,
                "performanceMIDINotes": performance.performancePlan.noteEvents.map(\.midiNote),
                "performanceControllers": performance.performancePlan.controllerEvents.count,
                "performedOccurrenceEventCounts": performance.notationProjection.performedOccurrences.map { $0.performanceEventIDs.count }
            ]
            let recordURL = directory.appendingPathComponent(name + ".json")
            #expect(!FileManager.default.fileExists(atPath: recordURL.path))
            try JSONSerialization.data(withJSONObject: record, options: [.prettyPrinted, .sortedKeys])
                .write(to: recordURL)
        }
        return Observation(source: source, written: written, performance: performance,
            prepared: prepared, hands: hands, presentation: presentation, scroll: scroll, paperRed: paperRed, paperHash: paperHash)
    }


    private func sameMusic(_ lhs: Observation, _ rhs: Observation) {
        #expect(lhs.performance.performancePlan.noteEvents == rhs.performance.performancePlan.noteEvents)
        #expect(lhs.performance.performancePlan.controllerEvents == rhs.performance.performancePlan.controllerEvents)
        #expect(lhs.performance.performancePlan.tempoEvents == rhs.performance.performancePlan.tempoEvents)
        #expect(lhs.hands == rhs.hands)
        #expect(lhs.source.notes.map(\.sourceID) == rhs.source.notes.map(\.sourceID))
        #expect(lhs.source.notes.map(\.tick) == rhs.source.notes.map(\.tick))
        #expect(lhs.source.notes.map(\.durationTicks) == rhs.source.notes.map(\.durationTicks))
        #expect(lhs.source.notes.map(\.fingerings) == rhs.source.notes.map(\.fingerings))
        #expect(lhs.performance.notationProjection.performedOccurrences.map(\.performanceEventIDs)
            == rhs.performance.notationProjection.performedOccurrences.map(\.performanceEventIDs))
    }

    @Test(arguments: ConditionalTechnicalFixtures.studies.map(\.name), [false, true])
    func conditionalTechnicalOriginalStudies(name: String, timewise: Bool) async throws {
        let prefix = name + (timewise ? "-timewise" : "-partwise")
        let baseline = try await snapshot(ConditionalTechnicalFixtures.original(name, timewise: timewise, variant: "baseline"), name: prefix + "-baseline")
        let result = try await snapshot(ConditionalTechnicalFixtures.original(name, timewise: timewise, variant: "actual"), name: prefix + "-actual")
        let canonical = try await snapshot(ConditionalTechnicalFixtures.original(name, timewise: timewise, variant: "canonical-control"), name: prefix + "-canonical-control")
        sameMusic(result, baseline)
        #expect(baseline.scroll.red == 0 && baseline.paperRed == 0)
        #expect(result.scroll.red > 0 && result.paperRed > 0)
        #expect(result.scroll.hash == canonical.scroll.hash && result.paperHash == canonical.paperHash)
        #expect(result.prepared.symbolFailures.isEmpty && result.prepared.imageFailures.isEmpty)
        #expect(result.source.notes.flatMap(\.fingerings).isEmpty)
        let declarations = result.source.notes.flatMap(\.performanceNotations)
        #expect(declarations.count == 1 && declarations[0].pointElement != nil)
        guard case .technicalSign? = declarations.first?.pointContent?.runs.first else {
            Issue.record("The authored technical sign needs its own typed meaning."); return
        }
        if name == "string" { #expect(result.performance.performancePlan.noteEvents.map(\.midiNote) == [108]) }
    }

    @Test(arguments: ["12", "14", "88"])
    func conditionalTechnicalStringNumbersUseAuthorMap(number: String) async throws {
        // This original author's treble-string map is explicit; no pitch is inferred from the number.
        let pitch: String = number == "12" ? "<step>A</step><octave>7</octave>"
            : number == "14" ? "<step>G</step><alter>1</alter><octave>7</octave>"
            : "<step>G</step><octave>5</octave>"
        let study = ConditionalTechnicalFixtures.studies.first { $0.name == "string" }!
        let input = ConditionalTechnicalFixtures.original("string", timewise: false, variant: "actual")
            .replacingOccurrences(of: "<step>C</step><octave>8</octave>", with: pitch)
            .replacingOccurrences(of: ">1</string>", with: ">\(number)</string>")
            .replacingOccurrences(of: study.premise, with: "Inside-piano string \(number); authored map, not a finger.")
        let result = try await snapshot(input, name: "number-\(number)")
        let baseline = try await snapshot(input.replacingOccurrences(of: "<string color=\"#FF0000\" placement=\"above\">\(number)</string>", with: ""), name: "number-\(number)-omitted")
        sameMusic(result, baseline)
        #expect(result.source.notes.first?.performanceNotations.first?.pointContent?.runs == [.technicalSign(.stringNumber(number))])
        #expect(result.prepared.symbolFailures.isEmpty)
        #expect(result.scroll.red > 0 && result.paperRed > 0)
        let mark = try #require(result.prepared.writtenPointMarks.first { $0.pointInk?.source.runs == [.technicalSign(.stringNumber(number))] })
        #expect(mark.pointInk!.bounds.width > 0 && mark.pointInk!.bounds.height > 0)
        #expect(baseline.scroll.red == 0 && baseline.paperRed == 0)
    }

    @Test(arguments: ["open-string", "snap-pizzicato"])
    func conditionalTechnicalZeroAndSnapUseDistinctAuthoredShapes(name: String) async throws {
        let study = ConditionalTechnicalFixtures.studies.first { $0.name == name }!
        let actual = ConditionalTechnicalFixtures.original(name, timewise: false, variant: "actual")
            .replacingOccurrences(of: study.premise, with: name == "open-string" ? "Full string open; no harmonic node." : "Snap toward the soundboard.")
            .replacingOccurrences(of: "placement=\"above\"", with: "placement=\"below\"")
        let control = ConditionalTechnicalFixtures.original(name, timewise: false, variant: "canonical-control")
            .replacingOccurrences(of: study.premise, with: name == "open-string" ? "Full string open; no harmonic node." : "Snap toward the soundboard.")
            .replacingOccurrences(of: "placement=\"above\"", with: "placement=\"below\"")
            .replacingOccurrences(of: "pluckedSnapPizzicatoAbove", with: "pluckedSnapPizzicatoBelow")
        let value = try await snapshot(actual, name: "\(name)-legible-below")
        let expected = try await snapshot(control, name: "\(name)-legible-control")
        sameMusic(value, expected)
        #expect(value.scroll.red > 0 && value.paperRed > 0)
        #expect(value.scroll.hash == expected.scroll.hash && value.paperHash == expected.paperHash)
        if name == "open-string" {
            let circle = try await snapshot(control.replacingOccurrences(of: "fingering0", with: "brassMuteOpen"), name: "open-string-circle-control")
            #expect(circle.scroll.hash != value.scroll.hash && circle.paperHash != value.paperHash)
        }
    }

    @Test(arguments: [false, true])
    func conditionalTechnicalOwnersLayersAndRepeatedVisits(timewise: Bool) async throws {
        let xml = conditionalCompound(timewise: timewise, signs: true)
        let result = try await snapshot(xml, name: "compound-\(timewise)")
        let baseline = try await snapshot(conditionalCompound(timewise: timewise, signs: false), name: "compound-\(timewise)-omitted")
        sameMusic(result, baseline)
        #expect(result.scroll.red > 0 && result.paperRed > 0)
        let points = result.performance.notationProjection.marks.filter { mark in
            mark.writtenPoint?.runs.contains { if case .technicalSign = $0 { return true }; return false } == true
        }
        #expect(!points.isEmpty && Set(points.map(\.id)).count == points.count)
        #expect(Set(points.compactMap(\.staff)) == [1, 2])
        #expect(Set(points.compactMap(\.voice)) == [1, 2])
        var visits: [String: Set<Int>] = [:]
        for mark in points {
            let point = try #require(mark.writtenPoint)
            guard case let .note(owner) = point.owner else { Issue.record("A technical sign must retain a note owner."); continue }
            #expect(mark.attachedNoteID == owner)
            #expect(result.performance.notationProjection.performedOccurrences.contains { $0.id == owner })
            visits[owner.sourceID.description + ":\(point.sourceElementOrdinal)", default: []].insert(owner.occurrenceIndex)
        }
        #expect(visits.values.allSatisfy { $0.count == 2 })
        let preparedVisits = GrandStaffNotationLayoutService().prepare(input: .init(
            projection: result.performance.notationProjection, measureSpans: result.performance.measureSpans))
        #expect(preparedVisits.symbolFailures.isEmpty)
        #expect(points.allSatisfy { point in preparedVisits.writtenPointMarks.contains { $0.id == point.id && $0.pointInk != nil } })
        let declarations = result.source.notes.flatMap(\.performanceNotations).filter { $0.pointContent != nil }
        #expect(declarations.contains { $0.editorial?.isReference == true })
        #expect(declarations.contains { $0.line.style.position.defaultX == 12 && $0.line.style.position.defaultY == 50 })
        #expect(result.source.notes.contains { $0.isRest && $0.performanceNotations.contains { $0.pointContent != nil } })
        #expect(result.source.notes.contains { $0.isGrace && $0.performanceNotations.contains { $0.pointContent != nil } })
    }

    @Test(arguments: ["note", "notations", "zero-staff"])
    func conditionalTechnicalVisibilityKeepsSourceAndRecovers(mode: String) async throws {
        let title = ConditionalTechnicalFixtures.studies.first { $0.name == "open-string" }!.premise
        var xml = ConditionalTechnicalFixtures.original("open-string", timewise: true, variant: "actual")
            .replacingOccurrences(of: title, with: "Open full string.")
        if mode == "note" { xml = xml.replacingOccurrences(of: "<note color=\"#0000FF\">", with: "<note color=\"#0000FF\" print-object=\"no\">") }
        if mode == "notations" { xml = xml.replacingOccurrences(of: "<notations>", with: "<notations print-object=\"no\">") }
        if mode == "zero-staff" { xml = xml.replacingOccurrences(of: "</staff-details>", with: "<staff-size>0</staff-size></staff-details>") }
        let hidden = try await snapshot(xml, name: "visibility-\(mode)")
        #expect(hidden.source.notes.first?.performanceNotations.first?.pointContent?.runs == [.technicalSign(.openString)])
        #expect(hidden.scroll.red == 0 && hidden.paperRed == 0)
        let restored = xml.replacingOccurrences(of: " print-object=\"no\"", with: "")
            .replacingOccurrences(of: "<staff-size>0</staff-size>", with: "<staff-size>100</staff-size>")
        let visible = try await snapshot(restored, name: "visibility-\(mode)-restored")
        sameMusic(hidden, visible)
        #expect(visible.scroll.red > 0 && visible.paperRed > 0)
    }

    @Test
    func conditionalTechnicalSharedGlyphFailuresAndInvalidRecovery() async throws {
        let missing = "ca01UnavailableGlyph"
        let invalidSigns = ["<open> </open>", "<open-string smufl=\"fingering0\"/>",
                            "<string>0</string>", "<stopped smufl=\"&#xA0;brassMuteClosed\"/>",
                            "<other-technical smufl=\"bad name\"/>"]
        for (index, invalid) in invalidSigns.enumerated() {
            let source = conditionalRecovery(invalid, direction: "")
            let value = try await snapshot(source, name: "invalid-recovery-\(index)")
            let omitted = try await snapshot(conditionalRecovery("", direction: ""), name: "invalid-recovery-\(index)-omitted")
            sameMusic(value, omitted)
            #expect(value.source.notes.first?.performanceNotations.first?.pointElement != nil)
            #expect(value.source.notes.first?.performanceNotations.first?.pointContent == nil)
            #expect(value.written.notationProjection.fallbacks.contains { $0.reason == .unsupportedPerformanceNotation })
            #expect(value.scroll.hash == omitted.scroll.hash && value.paperHash == omitted.paperHash)
        }
        let signs = "<other-technical smufl=\"\(missing)\"/><stopped smufl=\"\(missing)\"/>"
            + "<arrow smufl=\"\(missing)\"><arrow-direction>right</arrow-direction></arrow>"
        let direction = "<direction><direction-type><symbol>\(missing)</symbol></direction-type></direction>"
        let value = try await snapshot(conditionalRecovery(signs, direction: direction), name: "unknown-glyph-recovery")
        let omitted = try await snapshot(conditionalRecovery("", direction: ""), name: "unknown-glyph-recovery-omitted")
        sameMusic(value, omitted)
        #expect(value.prepared.symbolFailures.count == 4)
        #expect(value.prepared.symbolFailures.values.allSatisfy { $0 == .unavailableGlyph(missing) })
        for id in value.prepared.symbolFailures.keys {
            #expect(value.written.notationProjection.marks.contains { $0.id == id && $0.writtenPoint != nil })
        }
        #expect(value.prepared.imageFailures.isEmpty)
        #expect(value.scroll.hash == omitted.scroll.hash && value.paperHash == omitted.paperHash)
        #expect(value.scroll.red > 0 && value.paperRed > 0)
    }

    @Test(arguments: ["high-string14", "high-string1", "low", "rest", "explicit", "generic"])
    func conditionalTechnicalDefaultsStayOnTheDeclaredSideOfTheirActualOwner(caseName: String) async throws {
        let isOpen = caseName == "low" || caseName == "rest"
        let family = isOpen ? "open-string" : "string"
        let variant = caseName == "generic" ? "canonical-control" : "actual"
        var xml = ConditionalTechnicalFixtures.original(family, timewise: caseName == "rest", variant: variant)
        let study = ConditionalTechnicalFixtures.studies.first { $0.name == family }!
        var sign = variant == "canonical-control" ? study.canonical : study.technical
        if caseName == "high-string14" || caseName == "explicit" {
            let title = ConditionalTechnicalFixtures.studies.first { $0.name == "string" }!.premise
            xml = xml.replacingOccurrences(of: "<step>C</step><octave>8</octave>",
                    with: "<step>G</step><alter>1</alter><octave>7</octave>")
                .replacingOccurrences(of: ">1</string>", with: ">14</string>")
                .replacingOccurrences(of: title, with: "Inside-piano string 14; authored map, not a finger.")
            sign = sign.replacingOccurrences(of: ">1</string>", with: ">14</string>")
        } else if caseName == "low" {
            xml = xml.replacingOccurrences(of: "<octave>4</octave>", with: "<octave>1</octave>")
                .replacingOccurrences(of: "placement=\"above\"", with: "placement=\"below\"")
            sign = sign.replacingOccurrences(of: "placement=\"above\"", with: "placement=\"below\"")
        } else if caseName == "rest" {
            xml = xml.replacingOccurrences(of: "<pitch><step>C</step><octave>4</octave></pitch>",
                    with: "<rest><display-step>G</display-step><display-octave>7</display-octave></rest>")
                .replacingOccurrences(of: "<note><rest/>",
                    with: "<note><pitch><step>C</step><octave>4</octave></pitch>")
        }
        if caseName == "explicit" {
            let positioned = sign.replacingOccurrences(of: "placement=\"above\"", with: "placement=\"above\" default-y=\"0\"")
            xml = xml.replacingOccurrences(of: sign, with: positioned)
            sign = positioned
        }
        #expect(xml.contains(sign))
        let result = try await snapshot(xml, name: "owner-placement-" + caseName)
        let baseline = try await snapshot(xml.replacingOccurrences(of: sign, with: ""),
            name: "owner-placement-" + caseName + "-omitted")
        sameMusic(result, baseline)
        #expect(result.scroll.red > 0 && result.paperRed > 0)
        let mark = try #require(result.presentation.notationLayout.marks.first {
            if case .note = $0.pointInk?.source.owner { return true }; return false
        })
        let point = try #require(mark.pointInk)
        let view = result.presentation.viewportLayout
        let metrics = view.engravingMetrics, unit = view.globalUnit
        let staff = view.staffGeometry.frame(atTick: mark.tick).staff(mark.staffNumber)
        let baselineY = staff.bottom + mark.pointBaselineFromStaffBottom(metrics: metrics) * unit
        let inkTop = baselineY - point.bounds.maxY * unit
        let inkBottom = baselineY - point.bounds.minY * unit
        let ownerStep: Int
        let ownerBounds: GrandStaffGlyphBounds
        let ownerScale: Double
        if caseName == "rest" {
            let rest = try #require(result.presentation.notationLayout.rests.first { $0.id == mark.attachedRestID })
            ownerStep = rest.staffStep
            ownerBounds = try #require(rest.glyphToken.flatMap(metrics.bounds))
            ownerScale = rest.glyphScale(metrics: metrics) * staff.dimensions.inkScale
        } else {
            let item = try #require(result.presentation.notationLayout.items.first { $0.id == mark.attachedItemID })
            ownerStep = item.staffStep
            ownerBounds = try #require(item.noteheadBounds(metrics: metrics))
            ownerScale = item.glyphScale(metrics: metrics) * staff.dimensions.inkScale
        }
        let ownerY = staff.y(Double(ownerStep))
        let ownerTop = ownerY - ownerBounds.maxY * ownerScale * unit
        let ownerBottom = ownerY - ownerBounds.minY * ownerScale * unit
        if caseName == "explicit" {
            #expect(abs(baselineY - staff.top) < 1e-8)
        } else if caseName == "low" {
            #expect(inkTop > ownerBottom)
        } else {
            #expect(inkBottom < ownerTop)
        }
        if let folder = ProcessInfo.processInfo.environment["HAPPYPIANIST_TECHNICAL_EVIDENCE"] {
            let record: [String: Any] = [
                "owner": String(describing: point.source.owner), "markID": mark.id,
                "attachedItemID": mark.attachedItemID ?? "", "attachedRestID": mark.attachedRestID ?? "",
                "placement": String(describing: mark.placement),
                "sourceDefaultY": point.source.style.position.defaultY.map { $0 as Any } ?? NSNull(),
                "ownerStaffStep": ownerStep, "minimumStaffStep": mark.minimumStaffStep.map { $0 as Any } ?? NSNull(),
                "maximumStaffStep": mark.maximumStaffStep.map { $0 as Any } ?? NSNull(),
                "ownerTop": ownerTop, "ownerBottom": ownerBottom,
                "inkTop": inkTop, "inkBottom": inkBottom, "baselineY": baselineY,
                "staffTop": staff.top, "staffBottom": staff.bottom
            ]
            try JSONSerialization.data(withJSONObject: record, options: [.prettyPrinted, .sortedKeys]).write(
                to: URL(fileURLWithPath: folder).appendingPathComponent("owner-placement-" + caseName + "-geometry.json"))
        }
    }

    @Test
    func conditionalTechnicalNeutralLargeNumberUsesExistingTextAndCircleInk() async throws {
        let xml = conditionalRecovery("", direction: "")
        let observed = try await snapshot(xml, name: "neutral-number-owner")
        let owner = try #require(observed.prepared.writtenPointMarks.first?.pointInk?.source)
        for number in ["14", "88", "18446744073709551616"] {
            let mark = ScoreWrittenPointMark(owner: owner.owner, sourceElementOrdinal: owner.sourceElementOrdinal,
                horizontalOriginTick: owner.horizontalOriginTick, style: owner.style,
                runs: [.technicalSign(.stringNumber(number))], horizontalOrigin: owner.horizontalOrigin)
            let ink = try #require(GrandStaffPointInk.make(source: mark, kind: .symbol))
            #expect(ink.bounds.width.isFinite && ink.bounds.height.isFinite && ink.bounds.width > 0 && ink.bounds.height > 0)
            #expect(!ink.path.isEmpty && ink.source.runs == [.technicalSign(.stringNumber(number))])
        }
    }

    private func conditionalRecovery(_ first: String, direction: String) -> String {
        let note: (String, String) -> String = { pitch, signs in
            "<note color=\"#0000FF\"><pitch><step>\(pitch)</step><octave>4</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff><notations><technical>\(signs)</technical></notations></note>"
        }
        return "<score-partwise version=\"4.0\"><work><work-title>Inside-piano: untouched full string; signs never create a keyboard finger or event.</work-title></work><part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list><part id=\"P1\"><measure number=\"1\"><attributes><divisions>1</divisions><time><beats>2</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>\(direction)"
            + note("C", first) + note("D", "<open-string color=\"#FF0000\"/>") + "</measure></part></score-partwise>"
    }

    private func conditionalCompound(timewise: Bool, signs: Bool) -> String {
        func technical(_ body: String) -> String { signs ? body : "" }
        let first = """
        <attributes><divisions>2</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves>
        <clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        <barline location="left"><repeat direction="forward"/></barline>
        <note color="#0000FF"><pitch><step>C</step><octave>5</octave></pitch><duration>2</duration><voice>1</voice><type>quarter</type><staff>1</staff>
        <notations><level parentheses="yes">editor one</level><technical><fingering>2</fingering>\(technical("<fingernails color=\"#FF0000\" default-y=\"30\" relative-x=\"-15\"/><snap-pizzicato color=\"#FF0000\" placement=\"below\" default-y=\"-55\" relative-x=\"5\"/>"))</technical><ornaments><mordent/></ornaments></notations></note>
        <note color="#0000FF"><chord/><pitch><step>E</step><octave>5</octave></pitch><duration>2</duration><voice>1</voice><type>quarter</type><staff>1</staff><notations><technical>\(technical("<open color=\"#FF0000\" default-x=\"12\" default-y=\"50\"/>"))</technical></notations></note>
        <note color="#0000FF"><grace slash="yes"/><pitch><step>D</step><octave>5</octave></pitch><voice>1</voice><type>eighth</type><staff>1</staff><notations><technical>\(technical("<open-string color=\"#FF0000\"/>"))</technical></notations></note>
        <note color="#0000FF"><cue/><pitch><step>G</step><octave>5</octave></pitch><duration>2</duration><voice>1</voice><type>quarter</type><staff>1</staff><notations><technical>\(technical("<half-muted color=\"#FF0000\"/>"))</technical></notations></note>
        <note><rest/><duration>4</duration><voice>2</voice><type>half</type><staff>2</staff><notations><technical>\(technical("<stopped color=\"#FF0000\" placement=\"above\"/>"))</technical></notations></note>
        """
        let second = """
        <attributes><divisions>6</divisions><staff-details number="2"><staff-size>70</staff-size></staff-details></attributes>
        <note print-object="no" color="#0000FF"><pitch><step>C</step><octave>4</octave></pitch><duration>6</duration><voice>2</voice><type>quarter</type><staff>2</staff><notations><technical>\(technical("<fingernails color=\"#FF0000\"/>"))</technical></notations></note>
        <note color="#0000FF"><pitch><step>D</step><octave>4</octave></pitch><duration>6</duration><voice>2</voice><type>quarter</type><staff>2</staff><notations print-object="no"><technical>\(technical("<open-string color=\"#FF0000\"/>"))</technical></notations></note>
        <note color="#0000FF"><pitch><step>E</step><octave>4</octave></pitch><duration>12</duration><voice>2</voice><type>half</type><staff>2</staff>
        <notations><technical>\(technical("<string color=\"#FF0000\" font-size=\"18\" default-y=\"-30\">14</string>"))</technical></notations>
        <notations><level reference="yes" bracket="yes" size="cue">editor two</level><technical>\(technical("<open-string color=\"#FF0000\" default-y=\"20\"/>"))</technical></notations></note>
        <barline location="right"><repeat direction="backward" times="2"/></barline>
        """
        let root = timewise ? "score-timewise" : "score-partwise"
        let contents = timewise
            ? "<measure number=\"1\"><part id=\"P1\">\(first)</part></measure><measure number=\"2\"><part id=\"P1\">\(second)</part></measure>"
            : "<part id=\"P1\"><measure number=\"1\">\(first)</measure><measure number=\"2\">\(second)</measure></part>"
        return "<\(root) version=\"4.0\"><work><work-title>Original inside-piano study: open full strings, pluck, mute and use the author's numbered string map; all signs are written facts.</work-title></work><part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>\(contents)</\(root)>"
    }
}
