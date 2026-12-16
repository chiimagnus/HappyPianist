import Foundation
import MusicCore
import MusicXML
import NotationRasterTestSupport
@testable import PianoNotation
import ScorePerformance
@testable import ScorePreparation
import Testing

@MainActor
@Test(arguments: [false, true], [false, true])
func doubleTremoloPlaybackHighlightsOnlyTheActiveVisit(timewise: Bool, abbreviated: Bool) async throws {
    let type = timewise ? "score-timewise" : "score-partwise"
    let name = "overlay-\(type)-\(abbreviated ? "abbreviated" : "notes")"
    func endpoint(_ staff: Int) -> String {
        """
        <note><pitch><step>\(staff == 1 ? "E" : "F")</step><octave>\(staff == 1 ? 5 : 3)</octave></pitch>
        <duration>1</duration><voice>1</voice><type>half</type>
        <time-modification><actual-notes>2</actual-notes><normal-notes>1</normal-notes></time-modification>
        <staff>\(staff)</staff><notations><ornaments><tremolo type="\(staff == 1 ? "start" : "stop")">3</tremolo></ornaments></notations></note>
        """
    }
    let signature = """
    <attributes><divisions>1</divisions><time><beats>2</beats><beat-type>4</beat-type></time><staves>2</staves>
    <clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
    """
    let empty = "<note><rest measure=\"yes\"/><duration>2</duration><staff>1</staff></note>"
    func style(_ start: Bool) -> String {
        guard abbreviated else { return "" }
        let mark = start ? "<measure-repeat type=\"start\">1</measure-repeat>" : "<measure-repeat type=\"stop\"/>"
        return "<attributes><measure-style number=\"1\">\(mark)</measure-style></attributes>"
    }
    let repeating = "<barline location=\"left\"><repeat direction=\"forward\"/></barline>"
        + style(true) + endpoint(1) + endpoint(2)
        + "<barline location=\"right\"><repeat direction=\"backward\"/></barline>"
    let measures = [signature + empty, repeating, style(false) + empty].enumerated().map { i, body in
        let part = timewise ? "<part id=\"P1\">\(body)</part>" : body
        return "<measure number=\"\(i + 1)\">\(part)</measure>"
    }.joined()
    let xml = """
    <\(type) version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    \(timewise ? measures : "<part id=\"P1\">\(measures)</part>")</\(type)>
    """
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let input = try await ScorePreparationService().preparePerformanceSource(
        songID: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!,
        parsedScore: source, options: .r1ReferencePlayback)
    var hands: [ScoreSourceNoteID: ScoreHandAssignment] = [:]
    for note in source.notes where note.isSoundingNote {
        let id = try #require(note.sourceID)
        hands[MusicXMLCoreMapping.noteID(id)] = .init(hand: note.staff == 1 ? .right : .left, provenance: .user)
    }
    let facts = try input.preparePerformance(handAssignments: hands)
    let prepared = try facts.project(performancePlan: facts.performancePlan)
    let projection = prepared.notationProjection
    let plan = prepared.performancePlan
    try #require(plan.noteEvents.count == 32 && projection.doubleTremoloPairing.occurrences.count == 2)
    let folder = ProcessInfo.processInfo.environment["PIANO_TREMOLO_PLAYBACK_EVIDENCE"].map {
        URL(fileURLWithPath: $0)
    }
    if let folder {
        try Data(xml.utf8).write(to: folder.appendingPathComponent("\(name).musicxml"))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(plan).write(to: folder.appendingPathComponent("\(name).json"))
    }
    try PianoNotationFont.register()
    let service = GrandStaffNotationLayoutService()
    let model = service.prepare(input: .init(projection: projection, measureSpans: prepared.measureSpans))
    let timeline = try #require(prepared.attributeTimeline)
    for i in [0, 1, 16, 17] {
        let event = plan.noteEvents[i]
        let right = i.isMultiple(of: 2)
        let hand: ScoreHand = right ? .right : .left
        let overlay = ScoreNotationProjection.Overlay(activeEventIDs: [event.id], activeTickRange: nil)
        let tick = Double(event.performedOnTick)
        let layout = service.makeLayout(prepared: model, overlay: overlay, viewportWidthStaffSpaces: 500, scrollTick: tick)
        let items = layout.items.filter(\.isHighlighted)
        let symbols = layout.measureStyles.filter(\.isHighlighted)
        if abbreviated && right {
            #expect(items.isEmpty && symbols.count == 1)
            #expect(symbols.first?.highlightedHands == [hand])
            #expect(symbols.first?.symbol.startTick == event.writtenOnTick)
        } else {
            #expect(symbols.isEmpty && items.count == 1)
            #expect(items.first?.occurrenceID == event.performedNoteID.description)
            #expect(items.first?.staffNumber == (right ? 1 : 2))
            #expect(items.first?.highlightedHands == [hand])
        }
        let visual = VisualNotationModel(prepared: model, overlay: overlay,
            context: .init(attributeTimeline: timeline, atTick: event.performedOnTick))
        let image = try visualSnapshot(model: visual, scrollTick: tick,
            imageURL: folder?.appendingPathComponent("\(name)-\(i).png"), fullCanvas: true, inspectColors: true)
        let ink = try #require(image.chromaticInk)
        #expect(right ? ink.yellow > 0 && ink.cyan == 0 : ink.cyan > 0 && ink.yellow == 0)
    }
}
