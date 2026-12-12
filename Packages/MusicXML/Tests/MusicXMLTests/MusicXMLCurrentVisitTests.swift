import Foundation
import MusicXML
import Testing

@Test(arguments: ["default", "both", "secondary", "none"])
func currentTypedVisitsKeepSelectedPartsAndEqualTickInputOrder(selection: String) throws {
    let parsed = try currentVisitScore([[["C"], ["D"]], [["E"], ["F"]], [["G"], ["A"]]],
                                      ticksPerQuarter: 4)
    let c = try #require(parsed.notes.first { $0.partID == "P1" && $0.measureNumber == 1 })
    let d = try #require(parsed.notes.first { $0.partID == "P1" && $0.measureNumber == 2 })
    let e = try #require(parsed.notes.first { $0.partID == "P2" && $0.measureNumber == 1 })
    let f = try #require(parsed.notes.first { $0.partID == "P2" && $0.measureNumber == 2 })
    let g = try #require(parsed.notes.first { $0.partID == "P3" && $0.measureNumber == 1 })
    let a = try #require(parsed.notes.first { $0.partID == "P3" && $0.measureNumber == 2 })
    try #require(parsed.source != nil)
    let nilID = currentVisitNote(e, tick: 2, omittingSourceID: true)
    var current = parsed
    current.notes = [
        currentVisitNote(f, tick: 2),
        currentVisitNote(d, tick: 2),
        currentVisitNote(c, tick: 4),
        nilID,
        currentVisitNote(e, tick: 0),
        currentVisitNote(g, tick: 2),
        currentVisitNote(a, tick: 4),
    ]
    let before = current
    let includedPartIDs: Set<String>?
    let expected: [MusicXMLNoteEvent]
    switch selection {
    case "both":
        includedPartIDs = ["P1", "P2"]
        expected = [
            currentVisitNote(e, tick: 0, measureNumber: 1),
            currentVisitNote(f, tick: 2, measureNumber: 1),
            currentVisitNote(d, tick: 2, measureNumber: 1),
            currentVisitNote(nilID, tick: 2, measureNumber: 1),
            currentVisitNote(c, tick: 4, measureNumber: 2, occurrenceIndex: 1),
            currentVisitNote(e, tick: 8, measureNumber: 3, occurrenceIndex: 2),
            currentVisitNote(f, tick: 10, measureNumber: 3, occurrenceIndex: 2),
            currentVisitNote(d, tick: 10, measureNumber: 3, occurrenceIndex: 2),
            currentVisitNote(nilID, tick: 10, measureNumber: 3, occurrenceIndex: 2),
            currentVisitNote(c, tick: 12, measureNumber: 4, occurrenceIndex: 3),
        ]
    case "secondary":
        includedPartIDs = ["P2"]
        expected = [
            currentVisitNote(e, tick: 0, measureNumber: 1),
            currentVisitNote(f, tick: 2, measureNumber: 1),
            currentVisitNote(nilID, tick: 2, measureNumber: 1),
            currentVisitNote(e, tick: 8, measureNumber: 3, occurrenceIndex: 2),
            currentVisitNote(f, tick: 10, measureNumber: 3, occurrenceIndex: 2),
            currentVisitNote(nilID, tick: 10, measureNumber: 3, occurrenceIndex: 2),
        ]
    case "none":
        includedPartIDs = []
        expected = []
    default:
        includedPartIDs = nil
        expected = [
            currentVisitNote(d, tick: 2, measureNumber: 1),
            currentVisitNote(c, tick: 4, measureNumber: 2, occurrenceIndex: 1),
            currentVisitNote(d, tick: 10, measureNumber: 3, occurrenceIndex: 2),
            currentVisitNote(c, tick: 12, measureNumber: 4, occurrenceIndex: 3),
        ]
    }

    let expanded = MusicXMLStructureExpander().expandStructureIfPossible(
        score: current, includedPartIDs: includedPartIDs)
    #expect(expanded.didExpand && expanded.approximationReason == nil)
    #expect(expanded.score.notes == expected)
    #expect(expanded.score.source == parsed.source)
    #expect(current == before)
    if selection == "none" {
        #expect(expanded.score.measures.isEmpty)
    }

    let limited = MusicXMLStructureExpander(maxOutputMeasures: 1).expandStructureIfPossible(
        score: current, includedPartIDs: includedPartIDs)
    #expect(!limited.didExpand)
    #expect(limited.approximationReason == "structure-expansion-output-measure-limit")
    #expect(limited.score == current)
}

@Test func overlappingCurrentMeasureVisitsKeepEveryOccurrenceAndExcludeTheRightBoundary() throws {
    let parsed = try currentVisitScore([[["C", "D", "E"], ["F", "G", "A"]]])
    try #require(parsed.notes.count == 6 && parsed.measures.count == 2)
    try #require(parsed.notes.map(\.tick) == [0, 1, 2, 3, 4, 5])
    let c = parsed.notes[0]
    let d = parsed.notes[1]
    let e = parsed.notes[2]
    let f = parsed.notes[3]
    let g = parsed.notes[4]
    let a = parsed.notes[5]
    var current = parsed
    current.notes = [
        currentVisitNote(a, tick: 6),
        currentVisitNote(c, tick: 0),
        currentVisitNote(f, tick: 4),
        currentVisitNote(d, tick: 2),
        currentVisitNote(e, tick: 3),
        currentVisitNote(g, tick: 5),
    ]
    current.measures = [
        currentVisitMeasure(parsed.measures[0], start: 0, end: 4),
        currentVisitMeasure(parsed.measures[1], start: 2, end: 6),
    ]

    let expanded = MusicXMLStructureExpander().expandStructureIfPossible(score: current)
    #expect(expanded.didExpand && expanded.approximationReason == nil)
    #expect(expanded.score.notes == [
        currentVisitNote(c, tick: 0, measureNumber: 1),
        currentVisitNote(d, tick: 2, measureNumber: 1),
        currentVisitNote(e, tick: 3, measureNumber: 1),
        currentVisitNote(d, tick: 4, measureNumber: 2, occurrenceIndex: 1),
        currentVisitNote(e, tick: 5, measureNumber: 2, occurrenceIndex: 1),
        currentVisitNote(f, tick: 6, measureNumber: 2, occurrenceIndex: 1),
        currentVisitNote(g, tick: 7, measureNumber: 2, occurrenceIndex: 1),
        currentVisitNote(c, tick: 8, measureNumber: 3, occurrenceIndex: 2),
        currentVisitNote(d, tick: 10, measureNumber: 3, occurrenceIndex: 2),
        currentVisitNote(e, tick: 11, measureNumber: 3, occurrenceIndex: 2),
        currentVisitNote(d, tick: 12, measureNumber: 4, occurrenceIndex: 3),
        currentVisitNote(e, tick: 13, measureNumber: 4, occurrenceIndex: 3),
        currentVisitNote(f, tick: 14, measureNumber: 4, occurrenceIndex: 3),
        currentVisitNote(g, tick: 15, measureNumber: 4, occurrenceIndex: 3),
    ])
    #expect(expanded.score.measures.map(\.startTick) == [0, 4, 8, 12])
    #expect(expanded.score.measures.map(\.endTick) == [4, 8, 12, 16])
    #expect(expanded.score.source == parsed.source)
}

@Test(arguments: [(0, 0), (5, 2)])
func emptyAndReversedCurrentMeasureSpansKeepVisitsWithoutNotes(bounds: (Int, Int)) throws {
    let parsed = try currentVisitScore([[["C"]]])
    let originalMeasure = try #require(parsed.measures.first)
    var current = parsed
    current.measures = [currentVisitMeasure(originalMeasure, start: bounds.0, end: bounds.1)]

    let expanded = MusicXMLStructureExpander().expandStructureIfPossible(score: current)
    #expect(expanded.didExpand && expanded.approximationReason == nil)
    #expect(expanded.score.notes.isEmpty)
    #expect(expanded.score.measures.map(\.startTick) == [0, 0])
    #expect(expanded.score.measures.map(\.endTick) == [0, 0])
    #expect(expanded.score.measures.map(\.occurrenceIndex) == [0, 1])
    #expect(expanded.score.measures.map(\.sourceMeasureID) ==
            [originalMeasure.sourceMeasureID, originalMeasure.sourceMeasureID])
    #expect(expanded.score.source == parsed.source)
}

@Test(arguments: [(Int.min, Int.min + 2), (Int.max - 2, Int.max), (-2, 0), (0, 2)])
func signedCurrentMeasureBoundsRetainHalfOpenMembership(bounds: (Int, Int)) throws {
    let parsed = try currentVisitScore([[["C", "D", "E"]]])
    try #require(parsed.notes.count == 3 && parsed.measures.count == 1)
    let c = parsed.notes[0]
    let d = parsed.notes[1]
    let e = parsed.notes[2]
    var current = parsed
    current.notes = [
        currentVisitNote(e, tick: bounds.1),
        currentVisitNote(d, tick: bounds.0 + 1),
        currentVisitNote(c, tick: bounds.0),
    ]
    current.measures = [currentVisitMeasure(parsed.measures[0], start: bounds.0, end: bounds.1)]

    let expanded = MusicXMLStructureExpander().expandStructureIfPossible(score: current)
    #expect(expanded.didExpand && expanded.approximationReason == nil)
    #expect(expanded.score.notes == [
        currentVisitNote(c, tick: 0, measureNumber: 1),
        currentVisitNote(d, tick: 1, measureNumber: 1),
        currentVisitNote(c, tick: 2, measureNumber: 2, occurrenceIndex: 1),
        currentVisitNote(d, tick: 3, measureNumber: 2, occurrenceIndex: 1),
    ])
    #expect(expanded.score.measures.map(\.startTick) == [0, 2])
    #expect(expanded.score.measures.map(\.endTick) == [2, 4])
    #expect(expanded.score.source == parsed.source)
}

private func currentVisitScore(_ parts: [[[String]]], ticksPerQuarter: Int = 1) throws -> MusicXMLScore {
    let partList = parts.indices.map {
        "<score-part id=\"P\($0 + 1)\"><part-name>Flute</part-name></score-part>"
    }.joined()
    let body = parts.enumerated().map { partIndex, measures in
        let measuresXML = measures.enumerated().map { measureIndex, pitches in
            let attributes = measureIndex == 0 ? "<attributes><divisions>1</divisions></attributes>" : ""
            let forward = partIndex == 0 && measureIndex == 0
                ? "<barline location=\"left\"><repeat direction=\"forward\"/></barline>" : ""
            let backward = partIndex == 0 && measureIndex == measures.count - 1
                ? "<barline location=\"right\"><repeat direction=\"backward\"/></barline>" : ""
            let notes = pitches.map {
                "<note><pitch><step>\($0)</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>"
            }.joined()
            return "<measure number=\"\(measureIndex + 1)\">\(attributes)\(forward)\(notes)\(backward)</measure>"
        }.joined()
        return "<part id=\"P\(partIndex + 1)\">\(measuresXML)</part>"
    }.joined()
    return try MusicXMLParser(ticksPerQuarter: ticksPerQuarter).parse(data: Data("""
    <score-partwise version="4.0"><part-list>\(partList)</part-list>\(body)</score-partwise>
    """.utf8))
}

private func currentVisitMeasure(_ measure: MusicXMLMeasure, start: Int, end: Int) -> MusicXMLMeasure {
    .init(partID: measure.partID, measureNumber: measure.measureNumber,
          sourceMeasureIndex: measure.sourceMeasureIndex, sourceMeasureNumberToken: measure.sourceMeasureNumberToken,
          occurrenceIndex: measure.occurrenceIndex, startTick: start, endTick: end, repeatPass: measure.repeatPass,
          sourceReference: measure.sourceReference)
}

private func currentVisitNote(
    _ note: MusicXMLNoteEvent,
    tick: Int,
    measureNumber: Int? = nil,
    occurrenceIndex: Int = 0,
    omittingSourceID: Bool = false
) -> MusicXMLNoteEvent {
    .init(
        sourceID: omittingSourceID ? nil : note.sourceID,
        performedOccurrenceIndex: occurrenceIndex,
        partID: note.partID,
        measureNumber: measureNumber ?? note.measureNumber,
        tick: tick,
        durationTicks: note.durationTicks,
        hasExplicitDuration: note.hasExplicitDuration,
        writtenPitch: note.writtenPitch,
        writtenRhythm: note.writtenRhythm,
        noteheadToken: note.noteheadToken,
        appearance: note.appearance,
        sourceReference: note.sourceReference,
        performance: note.performance,
        isRest: note.isRest,
        isMeasureRest: note.isMeasureRest,
        isPrintObjectVisible: note.isPrintObjectVisible,
        isChord: note.isChord,
        isGrace: note.isGrace,
        isCue: note.isCue,
        staffTypeToken: note.staffTypeToken,
        ties: note.ties,
        slurs: note.slurs,
        tuplets: note.tuplets,
        stem: note.stem,
        beams: note.beams,
        staff: note.staff,
        voice: note.voice,
        voiceToken: note.voiceToken,
        articulations: note.articulations,
        arpeggiates: note.arpeggiates,
        performanceNotations: note.performanceNotations,
        fingerings: note.fingerings
    )
}
