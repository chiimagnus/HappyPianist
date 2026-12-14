import Foundation
import MusicCore
import MusicXML
@testable import ScorePreparation
import Testing

@Test
func mappedMeterAppearancePreservesIndependentAlternateAndRepeatRestoration() throws {
    let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>"
    let primary = """
        <time separator="horizontal" print-object="yes"><beats>3</beats><beat-type>4</beat-type>
        <interchangeable symbol="dotted-note" separator="vertical"><time-relation>equals</time-relation>
        <beats>6</beats><beat-type>8</beat-type></interchangeable></time>
        """
    let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">
        <measure number="1"><attributes><divisions>4</divisions>\(primary)<staves>2</staves></attributes>\(note)</measure>
        <measure number="2"><barline location="left"><repeat direction="forward"/></barline>\(note)</measure>
        <measure number="3"><attributes><time print-object="no"><beats>2</beats><beat-type>4</beat-type></time></attributes>\(note)<barline><repeat direction="backward"/></barline></measure>
        <measure number="4"><attributes><time number="1"><senza-misura/></time><time number="2" symbol="common"><senza-misura>X</senza-misura></time></attributes>\(note)</measure>
        </part></score-partwise>
        """
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let events = source.timeSignatureEvents.map(MusicXMLCoreMapping.timeSignature)
    #expect(events.count == 4)
    let meter = try #require(events.first?.meter)
    #expect(meter.components == [.init(beatGroups: [3], beatType: 4)])
    #expect(meter.totalBeats == 3 && meter.primaryBeatType == 4)
    #expect(meter.separator == .horizontal && meter.isPrintObjectVisible)
    let alternate = try #require(meter.interchangeable)
    #expect(alternate.components == [.init(beatGroups: [6], beatType: 8)])
    #expect(alternate.symbol == .dottedNote && alternate.separator == .vertical)
    #expect(alternate.relation == .equals)
    #expect(!events[1].meter.isPrintObjectVisible)
    #expect(events[1].meter.totalBeats == 2 && events[1].meter.interchangeable == nil)
    #expect(events[2].scope.staff == 1 && events[2].meter.isSenzaMisura && events[2].meter.senzaMisuraText == "")
    #expect(events[3].scope.staff == 2 && events[3].meter.isSenzaMisura && events[3].meter.senzaMisuraText == "X")
    #expect(events[3].meter.symbol == .common && events[3].meter.interchangeable == nil)
    let expansion = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
    #expect(expansion.approximationReason == nil)
    #expect(expansion.score.measures.map(\.sourceMeasureIndex) == [1, 2, 3, 2, 3, 4])
    let restored = try #require(expansion.score.measures.first { $0.sourceMeasureIndex == 2 && $0.occurrenceIndex > 1 })
    let timeline = try MusicXMLCoreMapping.attributeTimeline(expansion.score)
    #expect(timeline.meter(atTick: restored.startTick, staffNumber: 1) == meter)
    #expect(timeline.meter(atTick: restored.startTick, staffNumber: 2) == meter)
}

@Test
func mappedMeterWrittenAttributesRemainOriginalAcrossStaffScopeAndRepeatRestoration() throws {
    let attributes = [
        "number": "2", "id": "meter-style-original", "font-family": "Menlo",
        "font-size": "12", "font-style": "italic", "font-weight": "bold",
        "color": "#80FF0000", "default-x": "3.5", "default-y": "-10",
        "relative-x": "5", "relative-y": "7", "halign": "right", "valign": "top"
    ]
    let serialized = attributes.sorted { $0.key < $1.key }.map { "\($0.key)=\"\($0.value)\"" }.joined(separator: " ")
    let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>"
    let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">
        <measure number="1"><attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><time \(serialized)><beats>3</beats><beat-type>4</beat-type></time><staves>2</staves></attributes>\(note)</measure>
        <measure number="2"><barline location="left"><repeat direction="forward"/></barline>\(note)</measure>
        <measure number="3"><attributes><time><beats>2</beats><beat-type>4</beat-type></time></attributes>\(note)<barline><repeat direction="backward"/></barline></measure>
        <measure number="4"><attributes><time number="1" id="free-meter" font-weight="bold"><senza-misura>libero</senza-misura></time></attributes>\(note)</measure>
        </part></score-partwise>
        """
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    #expect(source.timeSignatureEvents.count == 4)
    let originalSource = try #require(source.timeSignatureEvents.first { $0.scope.staff == 2 })
    let original = MusicXMLCoreMapping.timeSignature(originalSource)
    #expect(originalSource.meter.style.sourceAttributes == MusicXMLOpaqueAttributes(attributes))
    #expect(original.meter.totalBeats == 3)
    #expect(source.timeSignatureEvents.last?.meter.style.sourceAttributes == MusicXMLOpaqueAttributes(["number": "1", "id": "free-meter", "font-weight": "bold"]))
    #expect(source.timeSignatureEvents.last?.meter.senzaMisuraText == "libero")
    let expanded = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
    #expect(expanded.approximationReason == nil)
    let visit = try #require(expanded.score.measures.first { $0.sourceMeasureIndex == 2 && $0.occurrenceIndex > 1 })
    let timeline = try MusicXMLCoreMapping.attributeTimeline(expanded.score)
    #expect(timeline.meter(atTick: visit.startTick, staffNumber: 1)?.totalBeats == 4)
    #expect(timeline.meter(atTick: visit.startTick, staffNumber: 2) == original.meter)
    #expect(source.timeSignatureEvents[1].meter.style.sourceAttributes == MusicXMLOpaqueAttributes(attributes))
}
