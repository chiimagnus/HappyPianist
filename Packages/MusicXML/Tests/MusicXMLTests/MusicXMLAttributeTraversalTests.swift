import Foundation
import MusicCore
import MusicXML
import Testing

@Test(arguments: ["repeat", "dal-segno", "coda"])
func performedAttributeStateFollowsTheOriginalMeasureAtDiscontinuousVisits(route: String) throws {
    let first = """
        <attributes><divisions>4</divisions><key><fifths>2</fifths></key>
        <key number="2"><fifths>-2</fifths></key>
        <time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves>
        <clef number="1"><sign>G</sign><line>2</line></clef>
        <clef number="2"><sign>F</sign><line>4</line></clef>
        <transpose><diatonic>-1</diatonic><chromatic>-2</chromatic></transpose></attributes>
        """
    let changed = """
        <attributes><key><fifths>4</fifths></key>
        <time><beats>2</beats><beat-type>8</beat-type></time>
        <clef number="1"><sign>F</sign><line>4</line></clef>
        <clef number="2"><sign>G</sign><line>2</line></clef>
        <transpose><diatonic>0</diatonic><chromatic>0</chromatic></transpose></attributes>
        """
    let note = """
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>
        <backup><duration>4</duration></backup>
        <note><pitch><step>C</step><octave>3</octave></pitch><duration>4</duration><type>quarter</type><staff>2</staff></note>
        """
    let measures: [String]
    switch route {
    case "repeat":
        measures = [first + note,
            "<barline location=\"left\"><repeat direction=\"forward\"/></barline>" + note,
            changed + note + "<barline><repeat direction=\"backward\"/></barline>", note]
    case "dal-segno":
        measures = [first + note, "<barline location=\"left\" segno=\"S\"><segno/></barline>" + note,
            changed + note + "<sound dalsegno=\"S\"/>", note]
    default:
        measures = [first + note + "<sound tocoda=\"C\" time-only=\"1\"/>",
            changed + note, "<barline location=\"left\" coda=\"C\"><coda/></barline>" + note, note]
    }
    let body = measures.enumerated().map { "<measure number=\"\($0.offset + 1)\">\($0.element)</measure>" }.joined()
    let xml = "<score-partwise version=\"4.0\"><part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list><part id=\"P1\">\(body)</part></score-partwise>"
    let source = try MusicXMLParser().parse(data: Data(xml.utf8))
    let result = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
    #expect(result.approximationReason == nil)
    let performed = result.score
    let expected = route == "coda" ? [1, 3, 4] : [1, 2, 3, 2, 3, 4]
    #expect(performed.measures.map(\.sourceMeasureIndex) == expected)
    let sourceTimeline = ScoreAttributeTimeline(timeSignatureEvents: source.timeSignatureEvents,
        keySignatureEvents: source.keySignatureEvents, clefEvents: source.clefEvents)
    let timeline = ScoreAttributeTimeline(timeSignatureEvents: performed.timeSignatureEvents,
        keySignatureEvents: performed.keySignatureEvents, clefEvents: performed.clefEvents)
    for visit in performed.measures {
        let original = try #require(source.measures.first { $0.sourceMeasureID == visit.sourceMeasureID })
        for staff in [1, 2] {
            let originalKey = sourceTimeline.keySignature(atTick: original.startTick, partID: "P1", staffNumber: staff)
            let actualKey = timeline.keySignature(atTick: visit.startTick, partID: "P1", staffNumber: staff)
            #expect(originalKey?.fifths == actualKey?.fifths)
            #expect(sourceTimeline.meter(atTick: original.startTick, partID: "P1", staffNumber: staff)
                == timeline.meter(atTick: visit.startTick, partID: "P1", staffNumber: staff))
            #expect(sourceTimeline.clef(atTick: original.startTick, partID: "P1", staffNumber: staff)?.signToken
                == timeline.clef(atTick: visit.startTick, partID: "P1", staffNumber: staff)?.signToken)
        }
        #expect(sourceTimeline.keySignature(atTick: original.startTick, partID: "P1")?.fifths
            == timeline.keySignature(atTick: visit.startTick, partID: "P1")?.fifths)
        #expect(source.transposeEvents.last { $0.tick <= original.startTick }?.chromatic
            == performed.transposeEvents.last { $0.tick <= visit.startTick }?.chromatic)
    }
    let destination = try #require(performed.measures.first { $0.sourceMeasureIndex == (route == "coda" ? 3 : 2)
        && $0.occurrenceIndex > (route == "coda" ? 0 : 1) })
    #expect(performed.timeSignatureEvents.filter { $0.tick == destination.startTick }.count == 1)
    #expect(performed.clefEvents.filter { $0.tick == destination.startTick }.count == 2)
    #expect(performed.keySignatureEvents.filter { $0.tick == destination.startTick }.count == (route == "coda" ? 1 : 2))
    #expect(source.keySignatureEvents.count == 3 && source.timeSignatureEvents.count == 2 && source.clefEvents.count == 4)
    #expect(performed.notes.count == expected.count * 2)
    #expect(performed.transposeEvents.filter { $0.tick == destination.startTick }.count == 1)
    #expect(source.transposeEvents.count == 2)
}

@Test(arguments: ["unchanged", "explicit", "stale-local", "staff-only"])
func attributeRestorationDoesNotDuplicateExplicitOrUnchangedStates(scenario: String) throws {
    let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>"
    let opening = "<attributes><divisions>4</divisions><key><fifths>2</fifths></key><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves><clef><sign>G</sign><line>2</line></clef><clef number=\"2\"><sign>F</sign><line>4</line></clef></attributes>"
    let explicit = scenario == "explicit" ? "<attributes><key><fifths>-1</fifths></key><clef><sign>F</sign><line>4</line></clef></attributes>" : ""
    let change: String
    switch scenario {
    case "explicit": change = "<attributes><key><fifths>4</fifths></key><clef><sign>G</sign><line>2</line></clef></attributes>"
    case "stale-local": change = "<attributes><key number=\"2\"><fifths>-3</fifths></key></attributes>"
    case "staff-only": change = "<attributes><clef><sign>C</sign><line>3</line></clef></attributes>"
    default: change = ""
    }
    let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">
        <measure number="1">\(opening)\(note)</measure>
        <measure number="2"><barline location="left"><repeat direction="forward"/></barline>\(explicit)\(note)</measure>
        <measure number="3">\(change)\(note)<barline><repeat direction="backward"/></barline></measure>
        </part></score-partwise>
        """
    let source = try MusicXMLParser().parse(data: Data(xml.utf8))
    let result = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
    #expect(result.approximationReason == nil)
    let performed = result.score
    let destination = try #require(performed.measures.first { $0.sourceMeasureIndex == 2 && $0.occurrenceIndex > 1 })
    let tick = destination.startTick
    let keys = performed.keySignatureEvents.filter { $0.tick == tick }
    let clefs = performed.clefEvents.filter { $0.tick == tick }
    let timeline = ScoreAttributeTimeline(timeSignatureEvents: performed.timeSignatureEvents,
        keySignatureEvents: performed.keySignatureEvents, clefEvents: performed.clefEvents)
    #expect(keys.count == (scenario == "explicit" || scenario == "stale-local" ? 1 : 0))
    #expect(clefs.count == (scenario == "explicit" || scenario == "staff-only" ? 1 : 0))
    #expect(performed.timeSignatureEvents.filter { $0.tick == tick }.isEmpty)
    for staff in [1, 2] {
        #expect(timeline.keySignature(atTick: tick, partID: "P1", staffNumber: staff)?.fifths == (scenario == "explicit" ? -1 : 2))
    }
    #expect(timeline.clef(atTick: tick, partID: "P1", staffNumber: 1)?.signToken == (scenario == "explicit" ? "F" : "G"))
    #expect(timeline.clef(atTick: tick, partID: "P1", staffNumber: 2)?.signToken == "F")
}
