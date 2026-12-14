import Foundation
import ImageIO
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import SwiftUI
import Testing

private enum PitchGestureFixture {
    static let names = ["scoop", "plop", "doit", "falloff"]
    static let shapes = ["straight", "curved"]
    static let types = ["solid", "dashed", "dotted", "wavy"]
    static let lengths = ["short", "medium", "long"]

    static func xml(timewise: Bool, staff: Int, attributes: String, hidden: Bool = false,
                    reference: Bool = false, editorial: String = "", omitted: Bool = false, only: String? = nil) -> String {
        let notes = names.enumerated().map { index, name in
            let notation = omitted || (only != nil && only != name) ? "" : "<notations\(hidden ? " print-object=\"no\"" : "")><level reference=\"\(reference ? "yes" : "no")\"\(editorial)>Edition</level><articulations><\(name) \(attributes)/></articulations></notations>"
            return "<note><pitch><step>\(["C", "D", "E", "F"][index])</step><octave>\(staff == 1 ? 5 : 3)</octave></pitch><duration>4</duration><voice>1</voice><type>quarter</type><stem>none</stem><staff>\(staff)</staff>\(notation)</note>"
        }.joined()
        let content = "<attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves><clef number=\"1\"><sign>G</sign><line>2</line></clef><clef number=\"2\"><sign>F</sign><line>4</line></clef></attributes><barline location=\"left\"><repeat direction=\"forward\"/></barline>\(notes)<barline location=\"right\"><repeat direction=\"backward\"/></barline>"
        let root = timewise ? "score-timewise" : "score-partwise"
        let body = timewise ? "<measure number=\"1\"><part id=\"P1\">\(content)</part></measure>" : "<part id=\"P1\"><measure number=\"1\">\(content)</measure></part>"
        return "<\(root) version=\"4.0\"><part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>\(body)</\(root)>"
    }
}

@MainActor
private struct PitchGestureSnapshot {
    let score: MusicXMLScore
    let plan: ScorePerformancePlan
    let projection: ScoreNotationProjection
    let presentation: GrandStaffNotationPresentation
    let raster: NotationRasterInk
    let paper: Data
    let paperImage: CGImage
    var marks: [GrandStaffNotationMark] {
        let sourceIDs = Set(score.notes.flatMap(\.appearance.articulationAppearances)
            .filter { PitchGestureFixture.names.contains($0.rawElementToken ?? "") }
            .compactMap { $0.sourceID.map(MusicXMLCoreMapping.notationID) })
        return presentation.notationLayout.marks.filter { mark in
            mark.articulationAppearance?.sourceID.map { sourceIDs.contains($0) } == true
        }
    }

    init(_ xml: String, viewportWidth: Double = 2000, lineSpacing: CGFloat = 16, colorScheme: ColorScheme = .light) async throws {
        score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: score)
        plan = makeTestScorePerformancePlan(from: expanded)
        projection = try ScoreNotationProjection(sourceScore: score)
            .associatingPerformance(plan: plan, sourceScore: score, performedScore: expanded)
        let timeline = MusicXMLCoreMapping.attributeTimeline(expanded)
        let prepared = GrandStaffNotationLayoutService().prepare(input: .init(projection: projection, measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure)))
        presentation = GrandStaffNotationPresentationViewModel().makePresentation(size: .init(width: viewportWidth, height: 800),
            lineSpacing: lineSpacing, prepared: prepared, overlay: .empty, context: .init(attributeTimeline: timeline, atTick: 0),
            focusedHand: nil, scrollTick: 0)
        raster = try notationRasterInk(presentation, colorScheme: colorScheme)
        let pages = try await GrandStaffScorePaperRenderer.openingPages(projection: projection,
            measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure), attributeTimeline: timeline, title: "Pitch gestures", composer: "",
            size: .init(width: 1200, height: 1400), maximumPages: 1)
        let firstPage = try #require(pages.first)
        paper = try #require(firstPage.dataProvider?.data) as Data
        paperImage = firstPage
    }

    func savePaperEvidence(_ name: String) throws {
        guard let directory = ProcessInfo.processInfo.environment["HAPPYPIANIST_PITCH_GESTURE_EVIDENCE"] else { return }
        let folder = URL(fileURLWithPath: directory, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let destination = try #require(CGImageDestinationCreateWithURL(
            folder.appendingPathComponent(name + ".png") as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, paperImage, nil)
        #expect(CGImageDestinationFinalize(destination))
    }

    func checkSound(against other: Self) {
        #expect(plan.noteEvents == other.plan.noteEvents)
        #expect(plan.tempoEvents == other.plan.tempoEvents)
        #expect(plan.controllerEvents == other.plan.controllerEvents)
    }

    func checkWrittenInk(staff: Int, hidden: Bool = false) {
        let source = score.notes.flatMap(\.appearance.articulationAppearances)
        #expect(source.map(\.rawElementToken) == PitchGestureFixture.names)
        #expect(source.allSatisfy { $0.isPrintObjectVisible != hidden })
        #expect(projection.fallbacks.filter { PitchGestureFixture.names.contains($0.sourceKindToken ?? "") }.isEmpty)
        #expect(marks.count == (hidden ? 0 : 8))
        #expect(Set(marks.map(\.id)).count == marks.count)
        #expect(marks.allSatisfy { $0.staffNumber == staff })
        let metrics = presentation.viewportLayout.engravingMetrics
        for mark in marks {
            let bounds = mark.pointInkBounds(metrics: metrics)
            #expect(bounds.map { $0.width > 0 && $0.height > 0 } == true)
            #expect(mark.writtenARGB == 0xFFFF0000)
        }
        #expect(hidden ? raster.red == 0 : raster.red > 0)
    }
}

@MainActor
@Test(arguments: [false, true], [1, 2])
private func pitchGesturesRetainAllLineStylesWithoutGeneratingSound(timewise: Bool, staff: Int) async throws {
    let empty = try await PitchGestureSnapshot(PitchGestureFixture.xml(timewise: timewise, staff: staff, attributes: "", omitted: true))
    var straightWidths: [String: Double] = [:]
    var rasters: Set<String> = []
    var papers: Set<Data> = []
    for shape in PitchGestureFixture.shapes {
        for type in PitchGestureFixture.types {
            for length in PitchGestureFixture.lengths {
                let attributes = "color=\"#FF0000\" line-shape=\"\(shape)\" line-type=\"\(type)\" line-length=\"\(length)\" dash-length=\"5\" space-length=\"3\""
                let written = try await PitchGestureSnapshot(PitchGestureFixture.xml(timewise: timewise, staff: staff, attributes: attributes))
                written.checkSound(against: empty)
                written.checkWrittenInk(staff: staff)
                for mark in written.marks {
                    let gesture = try #require(mark.articulationAppearance?.pitchGesture)
                    #expect(gesture.shape?.rawValue == shape && gesture.length?.rawValue == length)
                    #expect(gesture.lineType?.rawValue == type && gesture.dashLength == 5 && gesture.spaceLength == 3)
                }
                if !timewise, staff == 1, length == "medium" {
                    try written.savePaperEvidence(shape + "-" + type)
                }
                #expect(written.raster.hash != empty.raster.hash)
                #expect(written.paper != empty.paper)
                rasters.insert(written.raster.hash)
                papers.insert(written.paper)
                if shape == "straight", type == "solid", let first = written.marks.first,
                   let bounds = first.pointInkBounds(metrics: written.presentation.viewportLayout.engravingMetrics) {
                    straightWidths[length] = bounds.width
                }
            }
        }
    }
    #expect(rasters.count == 24 && papers.count == 24)
    #expect((straightWidths["short"] ?? 0) < (straightWidths["medium"] ?? 0))
    #expect((straightWidths["medium"] ?? 0) < (straightWidths["long"] ?? 0))
}

@MainActor
@Test(arguments: [false, true], [1, 2])
private func pitchGestureVisibilityEditorialAndPositionRemainIndependent(timewise: Bool, staff: Int) async throws {
    func snapshot(_ attrs: String = "", hidden: Bool = false, reference: Bool = false,
                  editorial: String = "", omitted: Bool = false) async throws -> PitchGestureSnapshot {
        try await PitchGestureSnapshot(PitchGestureFixture.xml(timewise: timewise, staff: staff,
            attributes: "color=\"#FF0000\" \(attrs)", hidden: hidden, reference: reference,
            editorial: editorial, omitted: omitted))
    }
    let empty = try await snapshot(omitted: true)
    let normal = try await snapshot()
    let explicitDefaults = try await snapshot("line-shape=\"curved\" line-length=\"medium\" line-type=\"solid\"")
    #expect(normal.raster.hash == explicitDefaults.raster.hash && normal.paper == explicitDefaults.paper)
    #expect(normal.score.notes.first?.appearance.articulationAppearances.first?.pitchGesture?.shape == nil)
    #expect(normal.marks.first?.articulationAppearance?.pitchGesture?.shape == nil)
    #expect(explicitDefaults.marks.first?.articulationAppearance?.pitchGesture?.shape == .curved)
    let hidden = try await snapshot(hidden: true)
    let reference = try await snapshot(reference: true)
    for value in [normal, hidden, reference] { value.checkSound(against: empty) }
    hidden.checkWrittenInk(staff: staff, hidden: true)
    #expect(hidden.raster.hash == empty.raster.hash && hidden.paper == empty.paper)
    normal.checkWrittenInk(staff: staff)
    if !timewise, staff == 1 { try normal.savePaperEvidence("default") }
    reference.checkWrittenInk(staff: staff)
    #expect(reference.raster.hash == normal.raster.hash && reference.paper == normal.paper)
    let editorialStyles = [" parentheses=\"yes\"", " bracket=\"yes\"", " parentheses=\"yes\" bracket=\"yes\"",
        " size=\"cue\"", " size=\"grace-cue\"", " size=\"large\""]
    let sourceStyles = ["placement=\"above\"", "placement=\"below\"", "relative-x=\"20\" relative-y=\"15\"",
        "default-x=\"30\" default-y=\"80\" relative-x=\"-10\" relative-y=\"-15\"", "font-size=\"large\""]
    var rasters: Set<String> = []
    for editorial in editorialStyles {
        let styled = try await snapshot(editorial: editorial)
        styled.checkSound(against: empty)
        styled.checkWrittenInk(staff: staff)
        #expect(styled.raster.hash != normal.raster.hash && styled.paper != normal.paper)
        if !timewise, staff == 1, editorial == editorialStyles[2] { try styled.savePaperEvidence("editorial-enclosures") }
        rasters.insert(styled.raster.hash)
    }
    #expect(rasters.count == editorialStyles.count)
    for attributes in sourceStyles {
        let styled = try await snapshot(attributes)
        styled.checkSound(against: empty)
        styled.checkWrittenInk(staff: staff)
        #expect(styled.raster.hash != normal.raster.hash && styled.paper != normal.paper)
    }
    let relative = try await snapshot("relative-x=\"20\" relative-y=\"15\"")
    let absolute = try await snapshot("default-x=\"30\" default-y=\"80\" relative-x=\"-10\" relative-y=\"-15\"")
    let direct = try await snapshot("default-x=\"20\" default-y=\"65\"")
    #expect(absolute.raster.hash == direct.raster.hash && absolute.paper == direct.paper)
    if !timewise, staff == 1 { try absolute.savePaperEvidence("explicit-position") }
    #expect(relative.marks.map(\.id) == normal.marks.map(\.id))
}

@MainActor
@Test(arguments: [false, true], [1, 2])
private func pitchGesturesKeepTheirWrittenSideAndPitchAcrossRepeatVisits(timewise: Bool, staff: Int) async throws {
    let written = try await PitchGestureSnapshot(PitchGestureFixture.xml(timewise: timewise, staff: staff, attributes: ""))
    #expect(written.marks.count == 8)
    let items = Dictionary(uniqueKeysWithValues: written.presentation.notationLayout.items.map { ($0.id, $0) })
    for mark in written.marks {
        let appearance = try #require(mark.articulationAppearance)
        let kind = try #require(appearance.writtenArticulation)
        let item = try #require(mark.attachedItemID.flatMap { items[$0] })
        let ink = try #require(mark.pitchGestureInk)
        let layout = written.presentation.viewportLayout.scoped(atTick: mark.tick, staffNumber: staff)
        let metrics = layout.engravingMetrics
        let extents = item.horizontalInkExtents(metrics: metrics)
        let x = Double(layout.xPosition(mark.xPosition, clamped: false) - layout.xPosition(item.xPosition, clamped: false))
            / Double(layout.lineSpacing) + (mark.writtenXOffset == nil ? (mark.rightOffsetStaffSpaces ?? 0) : 0)
        #expect(abs(mark.pointBaselineFromStaffBottom(metrics: metrics) + Double(item.staffStep) / 2) < 1e-9)
        switch kind {
        case .scoop, .plop:
            #expect(x + ink.bounds.maxX < -extents.left)
        case .doit, .falloff:
            #expect(x + ink.bounds.minX > extents.right)
        default:
            Issue.record("Expected a written pitch gesture")
        }
        switch kind {
        case .scoop, .falloff:
            #expect(ink.bounds.minY < -0.5 && ink.bounds.maxY < 0.1)
        case .plop, .doit:
            #expect(ink.bounds.maxY > 0.5 && ink.bounds.minY > -0.1)
        default: break
        }
    }
}

@MainActor
@Test(arguments: [false, true], [1, 2])
private func pitchGestureDashParametersOnlyAffectDashedInk(timewise: Bool, staff: Int) async throws {
    for type in PitchGestureFixture.types {
        let plain = try await PitchGestureSnapshot(PitchGestureFixture.xml(timewise: timewise, staff: staff,
            attributes: "line-type=\"\(type)\""))
        let spaced = try await PitchGestureSnapshot(PitchGestureFixture.xml(timewise: timewise, staff: staff,
            attributes: "line-type=\"\(type)\" dash-length=\"9\" space-length=\"6\""))
        plain.checkSound(against: spaced)
        #expect((plain.raster.hash == spaced.raster.hash) == (type != "dashed"))
        #expect((plain.paper == spaced.paper) == (type != "dashed"))
    }
}

@MainActor
@Test(arguments: [320.0, 640.0, 1280.0], [false, true])
private func pitchGestureNativeInkSurvivesViewportAndTheme(width: Double, dark: Bool) async throws {
    for spacing: CGFloat in [12, 20] {
        let xml = PitchGestureFixture.xml(timewise: false, staff: 1, attributes: "color=\"#FF0000\" line-type=\"wavy\"")
        let written = try await PitchGestureSnapshot(xml, viewportWidth: width, lineSpacing: spacing, colorScheme: dark ? .dark : .light)
        let hidden = try await PitchGestureSnapshot(xml.replacingOccurrences(of: "<notations>", with: "<notations print-object=\"no\">"),
            viewportWidth: width, lineSpacing: spacing, colorScheme: dark ? .dark : .light)
        written.checkSound(against: hidden)
        #expect(!written.marks.isEmpty && written.marks.allSatisfy { $0.pointInkBounds(metrics: written.presentation.viewportLayout.engravingMetrics) != nil })
        #expect(written.raster.red > 0 && hidden.raster.red == 0)
        #expect(written.raster.hash != hidden.raster.hash)
    }
}

/// Staff line size and notation size are independent. Written coordinates and
/// dash lengths retain the score's global tenths unit throughout both renderers.
@MainActor
@Test(arguments: [false, true], [1, 2])
private func pitchGestureScaledStaffKeepsNotePitchAndGlobalCoordinates(timewise: Bool, staff: Int) async throws {
    func snapshot(_ scaling: Int, _ attributes: String, only: String? = nil) async throws -> PitchGestureSnapshot {
        let xml = PitchGestureFixture.xml(timewise: timewise, staff: staff,
            attributes: "color=\"#FF0000\" " + attributes, only: only)
            .replacingOccurrences(of: "</attributes>", with:
                "<staff-details number=\"\(staff)\"><staff-size scaling=\"\(scaling)\">75</staff-size></staff-details></attributes>")
        return try await PitchGestureSnapshot(xml)
    }
    for scaling in [50, 100, 150] {
        for name in PitchGestureFixture.names {
            let base = try await snapshot(scaling, "", only: name)
            let box = try #require(base.raster.redBounds)
            let mark = try #require(base.marks.first)
            let item = try #require(base.presentation.notationLayout.items.first { $0.id == mark.attachedItemID })
            let layout = base.presentation.viewportLayout.scoped(atTick: mark.tick, staffNumber: staff)
            let noteY = layout.yPosition(staffStep: item.staffStep, staffNumber: staff) + layout.canvasYOffset
            // For a rising far end the lower ink edge is the note-side endpoint;
            // for a falling far end the upper edge is. Allow one raster pixel.
            let farIsAbove = name == "plop" || name == "doit"
            let edge = farIsAbove ? box.maxY : box.minY
            let halfStroke = 0.06 * Double(scaling) / 100 * 16
            let expected = noteY + (farIsAbove ? halfStroke : -halfStroke)
            #expect(abs(edge - expected) <= 1.1, "\(name), staff \(staff), scaling \(scaling): note-side ink must follow note pitch")
        }
        let base = try await snapshot(scaling, "")
        let relative = try await snapshot(scaling, "relative-y=\"10\"")
        let baseBox = try #require(base.raster.redBounds)
        let relativeBox = try #require(relative.raster.redBounds)
        let dy = relativeBox.midY - relative.presentation.viewportLayout.canvasYOffset
            - (baseBox.midY - base.presentation.viewportLayout.canvasYOffset)
        #expect(abs(dy + 16) <= 1.1, "relative-y=10 is one global staff space, scaling \(scaling)")
        let absolute = try await snapshot(scaling, "placement=\"below\" default-y=\"20\" relative-y=\"-10\"")
        let direct = try await snapshot(scaling, "placement=\"above\" default-y=\"10\"")
        #expect(absolute.raster.hash == direct.raster.hash && absolute.paper == direct.paper)
        let directBox = try #require(direct.raster.redBounds)
        let first = try #require(direct.marks.first)
        let layout = direct.presentation.viewportLayout.scoped(atTick: first.tick, staffNumber: staff)
        let top = staff == 1 ? layout.trebleTopLineY : layout.bassTopLineY
        // Symmetric up/down far ends center on the common absolute baseline.
        // Test the actual rendered pixels, not a second baseline calculation.
        #expect(abs(directBox.midY - layout.canvasYOffset - (top - 16)) <= 1.1)
        base.checkSound(against: relative)
        base.checkSound(against: direct)
    }
}


@Test(arguments: [false, true], [1, 2])
private func pitchGestureMappingPreservesDeclaredStyleEditorialAndSource(timewise: Bool, staff: Int) throws {
    let attributes = "color=\"#80FF0000\" placement=\"above\" font-size=\"12\" default-x=\"30\" default-y=\"80\" relative-x=\"-10\" relative-y=\"-15\""
    for declared in [false, true] {
        let line = declared ? " line-shape=\"straight\" line-length=\"long\" line-type=\"dashed\" dash-length=\"5.5\" space-length=\"3.25\"" : ""
        let xml = PitchGestureFixture.xml(timewise: timewise, staff: staff, attributes: attributes + line,
            hidden: true, reference: true, editorial: " parentheses=\"yes\" bracket=\"yes\" size=\"cue\"")
        let score = try MusicXMLParser(ticksPerQuarter: 480).parse(data: Data(xml.utf8))
        let projection = try ScoreNotationProjection(sourceScore: score)
        #expect(projection.sourceNotes.count == 4)
        for (index, note) in projection.sourceNotes.enumerated() {
            let source = try #require(score.notes[index].appearance.articulationAppearances.first)
            let mapped = try #require(note.appearance.articulationAppearances.first)
            let gesture = try #require(mapped.pitchGesture)
            #expect(mapped.writtenArticulation?.rawValue == PitchGestureFixture.names[index])
            #expect(gesture.shape == (declared ? .straight : nil))
            #expect(gesture.length == (declared ? .long : nil))
            #expect(gesture.lineType == (declared ? .dashed : nil))
            #expect(gesture.dashLength == (declared ? 5.5 : nil) && gesture.spaceLength == (declared ? 3.25 : nil))
            #expect(mapped.style.position == .init(defaultX: 30, defaultY: 80, relativeX: -10, relativeY: -15))
            #expect(mapped.style.color == 0x80FF0000 && mapped.style.placement == .above && mapped.style.fontSize == .points(12))
            #expect(!mapped.isPrintObjectVisible && mapped.editorial?.isReference == true)
            #expect(mapped.editorial?.level?.text == "Edition" && mapped.editorial?.display.size == .cue)
            #expect(mapped.editorial?.display.parenthesized == true && mapped.editorial?.display.bracketed == true)
            let identity = try #require(mapped.sourceID)
            #expect(identity.sourceOrdinal == source.sourceID?.sourceOrdinal)
            #expect(identity.sourceNoteID == note.id && identity.sourceNoteID.partID == "P1")
            #expect(source.sourceID?.sourceNoteID.sourceMeasureIndex == 1)
            #expect(identity.sourceNoteID.sourceMeasureIndex == 1 && identity.sourceNoteID.sourceMeasureNumberToken == "1")
            #expect(identity.sourceNoteID.staff == staff && identity.sourceNoteID.voice == 1 && identity.sourceNoteID.sourceOrdinal == index)
        }
    }
}

@MainActor
@Test(arguments: [false, true], [1, 2])
private func pitchGesturesKeepChordRestAndExtremeRegisterAttachments(timewise: Bool, staff: Int) async throws {
    for octave in [0, 9] {
        func xml(omitted: Bool) -> String {
            PitchGestureFixture.xml(timewise: timewise, staff: staff, attributes: "color=\"#FF0000\"", omitted: omitted)
                .replacingOccurrences(of: "<octave>\(staff == 1 ? 5 : 3)</octave>", with: "<octave>\(octave)</octave>")
                .replacingOccurrences(of: "<note><pitch><step>D</step>", with: "<note><chord/><pitch><step>D</step>")
                .replacingOccurrences(of: "<pitch><step>F</step><octave>\(octave)</octave></pitch>",
                    with: "<rest><display-step>F</display-step><display-octave>\(octave)</display-octave></rest>")
        }
        let written = try await PitchGestureSnapshot(xml(omitted: false))
        let control = try await PitchGestureSnapshot(xml(omitted: true))
        written.checkSound(against: control)
        written.checkWrittenInk(staff: staff)
        #expect(written.marks.filter { $0.attachedRestID != nil }.count == 2)
        let noteMarks = written.marks.filter { $0.attachedItemID != nil }
        #expect(noteMarks.count == 6)
        let items = Dictionary(uniqueKeysWithValues: written.presentation.notationLayout.items.map { ($0.id, $0) })
        let rests = Dictionary(uniqueKeysWithValues: written.presentation.notationLayout.rests.map { ($0.id, $0) })
        var expectedLow = Double.infinity, expectedHigh = -Double.infinity
        for mark in written.marks {
            let step = mark.attachedItemID.flatMap { items[$0]?.staffStep } ?? mark.attachedRestID.flatMap { rests[$0]?.staffStep }
            #expect(mark.minimumStaffStep == step && mark.maximumStaffStep == step)
            let ink = try #require(mark.pitchGestureInk)
            let layout = written.presentation.viewportLayout.scoped(atTick: mark.tick, staffNumber: staff)
            let y = layout.yPosition(staffStep: try #require(step), staffNumber: staff) + layout.canvasYOffset
            expectedLow = min(expectedLow, y - ink.bounds.maxY * 16)
            expectedHigh = max(expectedHigh, y - ink.bounds.minY * 16)
        }
        let red = try #require(written.raster.redBounds)
        #expect(abs(red.minY - expectedLow) <= 1.1 && abs(red.maxY - expectedHigh) <= 1.1)
    }
}


@MainActor
@Test(arguments: [false, true], [1, 2])
private func pitchGestureLongDashDeclarationsReachNativeInk(timewise: Bool, staff: Int) async throws {
    func snapshot(_ line: String) async throws -> PitchGestureSnapshot {
        try await PitchGestureSnapshot(PitchGestureFixture.xml(timewise: timewise, staff: staff,
            attributes: "color=\"#FF0000\" line-shape=\"straight\" line-length=\"long\" " + line, only: "doit"))
    }
    let solid = try await snapshot("line-type=\"solid\"")
    let ordinary = try await snapshot("line-type=\"dashed\" dash-length=\"5\" space-length=\"3\"")
    let full = try await snapshot("line-type=\"dashed\" dash-length=\"1000\" space-length=\"3\"")
    let first = try await snapshot("line-type=\"dashed\" dash-length=\"5\" space-length=\"1000\"")
    #expect(full.marks.first?.articulationAppearance?.pitchGesture?.dashLength == 1000)
    #expect(first.marks.first?.articulationAppearance?.pitchGesture?.spaceLength == 1000)
    // Butt caps make the full long dash slightly shorter than the round solid;
    // the actual colored coverage must still span nearly the whole gesture.
    #expect(Double(full.raster.redCoverage) > Double(solid.raster.redCoverage) * 0.75)
    #expect(Double(full.raster.redCoverage) > Double(ordinary.raster.redCoverage) * 1.2)
    #expect(Double(first.raster.redCoverage) < Double(ordinary.raster.redCoverage) * 0.5)
    for value in [ordinary, full, first] { value.checkSound(against: solid) }
}
