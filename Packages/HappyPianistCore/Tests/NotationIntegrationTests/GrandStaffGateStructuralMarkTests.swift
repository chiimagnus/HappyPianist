import Foundation
import MusicCore
import MusicXML
@testable import ScorePreparation
@testable import PianoNotation
import Testing

@Test(arguments: [false, true])
func gateStructuralMarksKeepTheirSidesWhenNeutralBoundarySourcesAreAmbiguous(reverse: Bool) throws {
    let measure = ScoreMeasureSpan(partID: "P1", measureNumber: 1, sourceMeasureIndex: 1,
        sourceMeasureNumberToken: "1", occurrenceIndex: 0, startTick: 0, endTick: 480)
    let source = ScoreSourceLocation(measure: measure.occurrenceID)
    let boundaries: [ScoreWrittenBarline] = [
        .init(measureOccurrenceID: measure.occurrenceID, sourceOrdinal: 0, tick: 0,
            staff: 1, location: .left, style: .regular, color: nil, repeatDirection: nil),
        .init(measureOccurrenceID: measure.occurrenceID, sourceOrdinal: 1, tick: 480,
            staff: 1, location: .right, style: .regular, color: nil, repeatDirection: nil),
    ]
    #expect(boundaries.map(\.sourceLocation) == [source, source])
    let marks: [ScoreNotationProjection.Mark] = [
        .init(id: "forward", tick: 0, staff: 1, voice: nil, kind: .repeatForward,
            text: nil, placement: .above, sourceLocation: source),
        .init(id: "backward", tick: 480, staff: 1, voice: nil, kind: .repeatBackward,
            text: nil, placement: .above, sourceLocation: source),
    ]
    let projection = ScoreNotationProjection(sourceNotes: [], marks: marks,
        writtenBarlines: reverse ? Array(boundaries.reversed()) : boundaries, measureSpans: [measure])
    let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection,
        measureSpans: [measure], viewportWidthStaffSpaces: 60, scrollTick: 0)
    #expect(layout.marks.count == 2)
    for (id, tick) in [("forward", 0), ("backward", 480)] {
        let mark = try #require(layout.marks.first { $0.id == id })
        let boundary = try #require(layout.barlines.first { $0.tick == tick })
        #expect(mark.sourceLocation == source)
        #expect(mark.xPosition == boundary.xPosition)
    }
}

@Test(arguments: [false, true], [false, true])
func gateFirstImplicitBoundaryKeepsDistinctZeroMeasureAddresses(timewise: Bool, explicit: Bool) throws {
    let partList = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
    let grace = "<note><grace/><pitch><step>C</step><octave>4</octave></pitch><type>eighth</type></note>"
    let note = "<note><pitch><step>D</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>"
    let bodies = [
        "<attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>"
            + (explicit ? "<barline location=\"left\"><repeat direction=\"forward\"/></barline>" : "") + grace,
        grace, note,
    ]
    let measuresXML = bodies.enumerated().map { index, body in
        "<measure number=\"\(index + 7)\">" + (timewise ? "<part id=\"P1\">\(body)</part>" : body) + "</measure>"
    }.joined()
    let form = timewise ? "score-timewise" : "score-partwise"
    let xml = "<\(form) version=\"4.0\">\(partList)" +
        (timewise ? measuresXML : "<part id=\"P1\">\(measuresXML)</part>") + "</\(form)>"
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    #expect(score.measures.map(\.startTick) == [0, 0, 0])
    #expect(score.measures.map(\.sourceMeasureNumberToken) == ["7", "8", "9"])
    let projection = try ScoreNotationProjection(sourceScore: score).associatingPerformance(
        plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)
    let measures = score.measures.map(MusicXMLCoreMapping.measure)
    let service = GrandStaffNotationLayoutService()
    let prepared = service.prepare(input: .init(projection: projection, measureSpans: measures))
    let ranges = try measures.map { measure in
        try #require(prepared.activePositionRange(.init(activeEventIDs: [], activeTickRange: nil,
            activeMeasureOccurrences: [measure.occurrenceID])))
    }
    if explicit { #expect(ranges[0].lowerBound > 0) }
    else { #expect(ranges[0].lowerBound == 0) }
    #expect(ranges.allSatisfy { $0.lowerBound < $0.upperBound })
    #expect(ranges[0].upperBound == ranges[1].lowerBound)
    #expect(ranges[1].upperBound == ranges[2].lowerBound)
    let layout = service.makeLayout(prepared: prepared, viewportWidthStaffSpaces: 60, scrollTick: 0)
    #expect(layout.barlines.count == (explicit ? 4 : 3))
    #expect(layout.items.count == 3)
    #expect(layout.barlines.filter { $0.appearance.forward == true }.count == (explicit ? 1 : 0))
}

@Test
func gateAbsentStavesKeepTheirActualBoundaryIdentity() {
    let measure = ScoreMeasureSpan(partID: "P1", measureNumber: 7, sourceMeasureIndex: 7,
        sourceMeasureNumberToken: "7", occurrenceIndex: 0, startTick: 0, endTick: 480)
    let owner = ScoreSourceLocation(measure: measure.occurrenceID)
    let staffLayout = ScoreStaffLayout(staffSpans: [1, 2].map {
        .init(staffNumber: $0, partID: "P1", startTick: 0, endTick: 480,
            definition: .init(isPresent: false), sourceLocation: owner)
    }, measureSpans: [measure])
    let source = ScoreWrittenBarline(measureOccurrenceID: measure.occurrenceID,
        sourceOrdinal: 0, tick: 0, staff: nil, location: .left, style: .regular,
        color: nil, repeatDirection: nil, sourceElementPath: [1, 0, 0])
    let expected = GrandStaffHorizontalSpacingService.BoundaryPosition(tick: 0,
        source: source.sourceLocation, location: .left)
    let boundaries = GrandStaffBarlineLayout.prepare(implicitTicks: [], written: [source],
        marks: [], staffLayout: staffLayout)[0] ?? []
    #expect(boundaries.count == 1)
    #expect(boundaries.first?.position == expected)
    #expect(boundaries.allSatisfy { $0.staffAnchors.isEmpty && $0.appearance.layers.isEmpty
        && !$0.appearance.isVisible })
}
