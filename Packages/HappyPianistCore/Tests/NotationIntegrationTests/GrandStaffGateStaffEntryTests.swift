import Foundation
import MusicCore
import MusicXML
import PianoPerformance
import ScorePerformance
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@MainActor
@Test(arguments: [false, true], [false, true])
func gateStaffEntryStateSurvivesNonNoteContentBeforeAttributes(timewise: Bool, zeroLength: Bool) async throws {
    try PianoNotationFont.register()
    let duration = zeroLength ? "<grace/>" : ""
    let rhythm = zeroLength ? "<type>eighth</type>" : "<duration>1</duration><type>quarter</type>"
    let note = "<note color=\"#0000FF\">\(duration)<pitch><step>C</step><octave>5</octave></pitch>\(rhythm)</note>"
    func entry(_ index: Int) -> String {
        "<barline location=\"left\"><bar-style color=\"#FF0000\">regular</bar-style></barline>"
        + "<direction placement=\"above\"><direction-type><words color=\"#FF0000\">ENTRY-\(index + 1)</words></direction-type><staff>\(index + 1)</staff></direction>"
    }
    let bodies = [
        entry(0) + "<attributes><divisions>1</divisions><staves>2</staves><staff-details number=\"2\"><staff-lines>9</staff-lines><staff-size scaling=\"75\">125</staff-size></staff-details></attributes>" + note,
        entry(1) + "<attributes><staves>1</staves></attributes>" + note,
        "<attributes><staves>2</staves><staff-details number=\"2\"><staff-lines>5</staff-lines><staff-size scaling=\"100\">100</staff-size></staff-details></attributes><note color=\"#0000FF\"><pitch><step>D</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type></note>",
    ]
    let xml = gateStaffEntryDocument(bodies, timewise: timewise)
    let name = "entering-\(timewise)-\(zeroLength)"
    let (source, value) = try await gateStaffEntryProduct(xml, name: name)
    let projection = value.writtenNotationProjection
    let timeline = try MusicXMLStaffLayoutTimeline(measures: source.measures,
        attributes: source.writtenAttributes, notes: source.notes)
    let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
        size: .init(width: 1200, height: 500), lineSpacing: 14, projection: projection,
        overlay: .empty, measureSpans: value.writtenMeasureSpans,
        context: .init(attributeTimeline: try MusicXMLCoreMapping.attributeTimeline(source), atTick: 0),
        focusedHand: nil, scrollTick: 0)
    let raster = try notationRasterInk(presentation, exportURL: gateStaffEntryOutput(name + ".png"))
    #expect(raster.red > 0 && raster.blue > 0)
    #expect(source.measures.map(\.startTick) == (zeroLength ? [0, 0, 0] : [0, 3840, 7680]))
    #expect(projection.sourceNotes.map(\.writtenOnTick) == source.notes.map(\.tick))
    #expect(source.writtenBarlines.count == 2 && source.writtenDirections.count == 2)
    for index in [0, 1] {
        let measure = source.measures[index]
        let owner = MusicXMLCoreMapping.measureOccurrence(measure.occurrenceID)
        let barlineReference = try #require(source.writtenBarlines[index].sourceReference)
        let directionReference = try #require(source.writtenDirections[index].sourceReference)
        #expect(barlineReference.partwiseElementPath == [1, index, 0])
        #expect(Array(directionReference.partwiseElementPath.prefix(3)) == [1, index, 1])
        let brace = ScoreStaffLayout.GroupSymbol(kind: .brace, topStaff: 1, bottomStaff: 2)
        for reference in [barlineReference, directionReference] {
            let location = ScoreSourceLocation(measure: owner, elementPath: reference.partwiseElementPath)
            let symbols = projection.staffLayout.groups(atTick: measure.startTick, atSource: location).compactMap(\.symbol)
            #expect(symbols == (index == 0 ? [] : [brace]))
            for staff in [1, 2] {
                let inheritedLower = staff == 2 && index == 1
                let expected = ScoreStaffLayout.Definition(isPresent: staff == 1 || index == 1,
                    lineCount: inheritedLower ? 9 : 5, staffSizePercent: inheritedLower ? 125 : nil,
                    notationSizePercent: inheritedLower ? 75 : nil)
                let sdk = timeline.definition(measure: measure.sourceMeasureID, offset: 0,
                    staff: staff, sourceReference: reference)
                let core = projection.staffLayout.pianoDefinition(staffNumber: staff,
                    atTick: measure.startTick, atSource: location)
                #expect(MusicXMLCoreMapping.staffDefinition(sdk) == expected)
                #expect(core == expected)
                print("GATE_STAFF_ENTRY|\(name)|measure=\(index)|path=\(reference.partwiseElementPath)|staff=\(staff)|sdk=\(sdk)|core=\(core)")
            }
        }
        let after = try #require(source.notes[index].sourceReference)
        #expect(after.partwiseElementPath == [1, index, 3])
        for reference in [after, nil] as [MusicXMLSourceReference?] {
            let sdk = timeline.definition(measure: measure.sourceMeasureID, offset: 0, staff: 2,
                sourceReference: reference)
            let location = ScoreSourceLocation(measure: owner, elementPath: reference?.partwiseElementPath)
            let core = projection.staffLayout.pianoDefinition(staffNumber: 2, atTick: measure.startTick, atSource: location)
            let expected = ScoreStaffLayout.Definition(isPresent: index == 0, lineCount: 9,
                staffSizePercent: 125, notationSizePercent: 75)
            #expect(MusicXMLCoreMapping.staffDefinition(sdk) == expected)
            #expect(core == expected)
            let symbols = projection.staffLayout.groups(atTick: measure.startTick, atSource: location).compactMap(\.symbol)
            #expect(symbols == (index == 0 ? [brace] : []))
        }
        let globalSymbols = projection.staffLayout.groups(atTick: measure.startTick).compactMap(\.symbol)
        #expect(globalSymbols == (zeroLength || index == 0 ? [brace] : []))
        let mark = try #require(presentation.notationLayout.marks.first { $0.text == "ENTRY-\(index + 1)" })
        #expect(mark.sourceLocation?.measure == owner && mark.staffNumber == index + 1)
        #expect(mark.dimensions.lineCount == (index == 0 ? 5 : 9))
        #expect(mark.dimensions.staffScale == (index == 0 ? 1 : 1.25))
        let typed = projection.writtenBarlines[index]
        let boundaries = GrandStaffBarlineLayout.prepare(implicitTicks: [], written: [typed], marks: [],
            staffLayout: projection.staffLayout)[measure.startTick] ?? []
        #expect(Set(boundaries.flatMap(\.staffNumbers)) == Set(index == 0 ? [1] : [1, 2]))
    }
}

@MainActor
@Test(arguments: [false, true])
func gateHiddenStavesRetainTheirActualBoundaryIdentity(timewise: Bool) async throws {
    try PianoNotationFont.register()
    let note = "<note color=\"#0000FF\"><pitch><step>C</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type></note>"
    let bodies = [
        "<attributes><divisions>1</divisions><staves>2</staves><staff-details number=\"1\" print-object=\"no\"/><staff-details number=\"2\" print-object=\"no\"/></attributes><barline location=\"left\"><bar-style color=\"#FF0000\">regular</bar-style></barline>" + note,
        "<attributes><staff-details number=\"1\" print-object=\"yes\"/><staff-details number=\"2\" print-object=\"yes\"/></attributes>" + note,
    ]
    let name = "hidden-boundary-\(timewise)"
    let (_, value) = try await gateStaffEntryProduct(gateStaffEntryDocument(bodies, timewise: timewise), name: name)
    let projection = value.writtenNotationProjection
    let boundary = try #require(projection.writtenBarlines.first)
    #expect(boundary.sourceElementPath == [1, 0, 1])
    let expected = GrandStaffHorizontalSpacingService.BoundaryPosition(tick: boundary.tick,
        source: boundary.sourceLocation, location: boundary.location)
    let boundaries = GrandStaffBarlineLayout.prepare(implicitTicks: [], written: [boundary], marks: [],
        staffLayout: projection.staffLayout)[boundary.tick] ?? []
    #expect(boundaries.count == 1)
    #expect(boundaries.first?.position == expected)
    let anchors = boundaries.flatMap(\.staffAnchors)
    #expect(anchors.map(\.staff) == [1, 2])
    #expect(anchors.allSatisfy { $0.sourceLocation == boundary.sourceLocation })
    for anchor in anchors {
        let tick = try #require(anchor.tick)
        #expect(!projection.staffLayout.pianoDefinition(staffNumber: anchor.staff, atTick: tick,
                                                       atSource: anchor.sourceLocation).printsStaff)
    }
    let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
        size: .init(width: 800, height: 300), lineSpacing: 14, projection: projection,
        overlay: .init(activeEventIDs: [], activeTickRange: nil, activeMeasureOccurrences: [boundary.measureOccurrenceID]),
        measureSpans: value.writtenMeasureSpans, context: nil, focusedHand: nil, scrollTick: 0)
    let raster = try notationRasterInk(presentation, exportURL: gateStaffEntryOutput(name + ".png"))
    #expect(raster.red == 0 && raster.blue == 0)
}

@MainActor
@Test(arguments: [false, true])
func gateTerminalZeroMeasureKeepsItsFinalGroupState(timewise: Bool) async throws {
    let bodies = [
        "<attributes><divisions>1</divisions><staves>2</staves></attributes><note><pitch><step>C</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type></note>",
        "<barline location=\"left\"><bar-style>regular</bar-style></barline><direction><direction-type><words>BEFORE</words></direction-type><staff>2</staff></direction><attributes><staves>1</staves></attributes><note><grace/><pitch><step>D</step><octave>5</octave></pitch><type>eighth</type></note>",
    ]
    let (source, value) = try await gateStaffEntryProduct(
        gateStaffEntryDocument(bodies, timewise: timewise), name: "terminal-zero-group-\(timewise)")
    #expect(source.measures.map(\.startTick) == [0, 3840])
    #expect(source.measures.map(\.endTick) == [3840, 3840])
    #expect(source.notes.map(\.tick) == [0, 3840])
    #expect(value.writtenNotationProjection.sourceNotes.map(\.writtenOnTick) == [0, 3840])
    let measure = try #require(source.measures.last)
    let owner = MusicXMLCoreMapping.measureOccurrence(measure.occurrenceID)
    let timeline = try MusicXMLStaffLayoutTimeline(measures: source.measures,
        attributes: source.writtenAttributes, notes: source.notes)
    let layout = value.writtenNotationProjection.staffLayout
    let brace = ScoreStaffLayout.GroupSymbol(kind: .brace, topStaff: 1, bottomStaff: 2)
    for reference in [try #require(source.writtenBarlines.first?.sourceReference),
                      try #require(source.writtenDirections.first?.sourceReference)] {
        let location = ScoreSourceLocation(measure: owner, elementPath: reference.partwiseElementPath)
        #expect(timeline.definition(measure: measure.sourceMeasureID, offset: 0,
            staff: 2, sourceReference: reference).isPresent)
        #expect(layout.pianoDefinition(staffNumber: 2, atTick: 3840, atSource: location).isPresent)
        #expect(layout.groups(atTick: 3840, atSource: location).compactMap(\.symbol) == [brace])
    }
    let after = try #require(source.notes.last?.sourceReference)
    #expect(after.partwiseElementPath == [1, 1, 3])
    for reference in [after, nil] as [MusicXMLSourceReference?] {
        let location = ScoreSourceLocation(measure: owner, elementPath: reference?.partwiseElementPath)
        #expect(!timeline.definition(measure: measure.sourceMeasureID, offset: 0,
            staff: 2, sourceReference: reference).isPresent)
        #expect(!layout.pianoDefinition(staffNumber: 2, atTick: 3840, atSource: location).isPresent)
        let groups = layout.groups(atTick: 3840, atSource: location)
        #expect(groups.compactMap(\.symbol).isEmpty)
    }
    let final = layout.groups(atTick: 3840)
    #expect(final.compactMap(\.symbol).isEmpty)
    #expect(layout.pianoDefinition(staffNumber: 1, atTick: 3840).isPresent)
    #expect(!layout.pianoDefinition(staffNumber: 2, atTick: 3840).isPresent)
}

private func gateStaffEntryDocument(_ bodies: [String], timewise: Bool) -> String {
    let list = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
    let measures = bodies.enumerated().map { index, body in
        "<measure number=\"\(index + 1)\">" + (timewise ? "<part id=\"P1\">\(body)</part>" : body) + "</measure>"
    }.joined()
    let root = timewise ? "score-timewise" : "score-partwise"
    return "<\(root) version=\"4.0\">\(list)" + (timewise ? measures : "<part id=\"P1\">\(measures)</part>") + "</\(root)>"
}

private func gateStaffEntryOutput(_ name: String) -> URL? {
    ProcessInfo.processInfo.environment["HAPPYPIANIST_GATE_SOURCE_EVIDENCE"].map {
        URL(fileURLWithPath: $0, isDirectory: true).appendingPathComponent(name)
    }
}

private func gateStaffEntryProduct(_ xml: String, name: String) async throws -> (MusicXMLScore, PreparedScorePerformance) {
    if let output = gateStaffEntryOutput(name + ".musicxml") {
        try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(xml.utf8).write(to: output)
    }
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let input = try await ScorePreparationService().preparePerformanceSource(
        songID: UUID(uuidString: "13131313-1414-4545-8989-010101010101")!, parsedScore: source, options: .written)
    let facts = try input.preparePerformance(handAssignments: PianoHandRouter().assignments(for: input.handRoutingInput))
    let value = try facts.project(performancePlan: facts.performancePlan)
    if let output = gateStaffEntryOutput(name + "-events.json") {
        try JSONEncoder().encode(value.performancePlan.noteEvents).write(to: output)
    }
    return (source, value)
}
