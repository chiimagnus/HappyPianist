import Foundation
import MusicCore
import MusicXML
@testable import ScorePreparation
import Testing

@Test(arguments: [false, true])
func gateAttributeEntryQueryDistinguishesAdjacentZeroVisits(timewise: Bool) throws {
    let bodies = [
        """
        <attributes><divisions>1</divisions><key><fifths>2</fifths></key>
        <clef><sign>G</sign><line>2</line></clef></attributes>
        <note><grace/><pitch><step>C</step><octave>4</octave></pitch><type>eighth</type></note>
        """,
        """
        <attributes><key><fifths>4</fifths></key><clef><sign>F</sign><line>4</line></clef></attributes>
        <note><grace/><pitch><step>D</step><octave>4</octave></pitch><type>eighth</type></note>
        """,
        """
        <attributes><key><fifths>-1</fifths></key><clef><sign>C</sign><line>3</line></clef></attributes>
        <note><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
        """
    ]
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter)
        .parse(data: Data(gateAttributeDocument(bodies, timewise: timewise).utf8))
    #expect(source.measures.map(\.startTick) == [0, 0, 0])
    #expect(source.measures.prefix(2).allSatisfy { $0.startTick == $0.endTick })
    let timeline = try MusicXMLCoreMapping.attributeTimeline(source)
    for index in [1, 2] {
        let measure = source.measures[index]
        let owner = ScoreSourceLocation(measure: MusicXMLCoreMapping.measureOccurrence(measure.occurrenceID))
        let previousKey = [2, 4][index - 1], currentKey = [4, -1][index - 1]
        let previousClef = ["G", "F"][index - 1], currentClef = ["F", "C"][index - 1]
        #expect(timeline.keySignature(atTick: measure.startTick, partID: "P1", staffNumber: 1,
            atSource: owner, includingPosition: false)?.fifths == previousKey)
        #expect(timeline.clef(atTick: measure.startTick, partID: "P1", staffNumber: 1,
            atSource: owner, includingPosition: false)?.clef.signToken == previousClef)
        #expect(timeline.keySignature(atTick: measure.startTick, partID: "P1", staffNumber: 1,
            atSource: owner)?.fifths == currentKey)
        #expect(timeline.clef(atTick: measure.startTick, partID: "P1", staffNumber: 1,
            atSource: owner)?.clef.signToken == currentClef)
        print("GATE_ZERO_ATTRIBUTE_ENTRY|timewise=\(timewise)|visit=\(measure.occurrenceIndex)|tick=\(measure.startTick)|before=\(previousKey),\(previousClef)|inclusive=\(currentKey),\(currentClef)")
    }
}

@Test(arguments: [false, true])
func gateRestoredAttributesAndExplicitChildrenKeepSourcePrecedence(timewise: Bool) throws {
    let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff></note>"
    let bodies = [
        """
        <attributes><divisions>1</divisions><key><fifths>2</fifths></key><staves>2</staves>
        <clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        \(note)
        """,
        """
        <barline location="left"><repeat direction="forward"/></barline>
        <attributes><key number="1"><fifths>4</fifths></key><clef number="1"><sign>G</sign><line>2</line></clef></attributes>
        <attributes><key number="1"><fifths>5</fifths></key><clef number="1"><sign>C</sign><line>3</line></clef></attributes>
        \(note)
        """,
        """
        <attributes><key><fifths>-1</fifths></key><clef number="1"><sign>F</sign><line>4</line></clef>
        <clef number="2"><sign>G</sign><line>2</line></clef></attributes>
        \(note)<barline><repeat direction="backward"/></barline>
        """,
        note
    ]
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter)
        .parse(data: Data(gateAttributeDocument(bodies, timewise: timewise).utf8))
    let expansion = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
    #expect(expansion.approximationReason == nil)
    let performed = expansion.score
    let repeated = try #require(performed.measures.filter { $0.sourceMeasureNumberToken == "2" }.last)
    #expect(repeated.repeatPass == 2)
    let owner = ScoreSourceLocation(measure: MusicXMLCoreMapping.measureOccurrence(repeated.occurrenceID))
    let keys = performed.keySignatureEvents.map(MusicXMLCoreMapping.keySignatureEvent)
    let clefs = performed.clefEvents.map(MusicXMLCoreMapping.clefEvent)
    let atEntry = keys.filter { $0.sourceLocation?.measure == owner.measure && $0.tick == repeated.startTick }
    #expect(atEntry.contains { $0.scope.staff == nil && $0.sourceLocation?.elementPath == nil && $0.fifths == 2 })
    #expect(atEntry.filter { $0.scope.staff == 1 && $0.sourceLocation?.elementPath != nil }.map(\.fifths) == [4, 5])
    for reverse in [false, true] {
        let timeline = ScoreAttributeTimeline(timeSignatureEvents: [],
            keySignatureEvents: reverse ? Array(keys.reversed()) : keys,
            clefEvents: reverse ? Array(clefs.reversed()) : clefs,
            displayStaffScopes: [1: .init(partID: "P1", staff: 1, voice: nil), 2: .init(partID: "P1", staff: 2, voice: nil)],
            measureSpans: performed.measures.map(MusicXMLCoreMapping.measure))
        #expect([1, 2].map { timeline.keySignature(atTick: repeated.startTick, partID: "P1",
            staffNumber: $0, atSource: owner)?.fifths } == [5, 2])
        #expect([1, 2].map { timeline.clef(atTick: repeated.startTick, partID: "P1",
            staffNumber: $0, atSource: owner)?.clef.signToken } == ["C", "F"])
        #expect([1, 2].map { timeline.keySignature(atTick: repeated.startTick, partID: "P1",
            staffNumber: $0, atSource: owner, includingPosition: false)?.fifths } == [-1, -1])
        #expect([1, 2].map { timeline.clef(atTick: repeated.startTick, partID: "P1",
            staffNumber: $0, atSource: owner, includingPosition: false)?.clef.signToken } == ["F", "G"])
        print("GATE_RESTORED_ATTRIBUTE_ORDER|timewise=\(timewise)|reverse=\(reverse)|visit=\(repeated.occurrenceIndex)|key=5,2|clef=C,F|before=-1,-1;F,G")
    }
}

private func gateAttributeDocument(_ bodies: [String], timewise: Bool) -> String {
    let partList = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
    if timewise {
        let measures = bodies.enumerated().map { index, body in
            "<measure number=\"\(index + 1)\"><part id=\"P1\">\(body)</part></measure>"
        }.joined()
        return "<score-timewise version=\"4.0\">\(partList)\(measures)</score-timewise>"
    }
    let measures = bodies.enumerated().map { index, body in
        "<measure number=\"\(index + 1)\">\(body)</measure>"
    }.joined()
    return "<score-partwise version=\"4.0\">\(partList)<part id=\"P1\">\(measures)</part></score-partwise>"
}
