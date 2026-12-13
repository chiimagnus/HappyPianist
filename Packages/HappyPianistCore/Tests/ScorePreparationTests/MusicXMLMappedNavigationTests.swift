import Foundation
import MusicCore
import MusicXML
@testable import ScorePreparation
import Testing

private let navigationAttributes = "<attributes><divisions>4</divisions><time><beats>1</beats><beat-type>4</beat-type></time></attributes>"

private func navigationNote(_ step: String) -> String {
    "<note><pitch><step>\(step)</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type></note>"
}

private func navigationSound(_ attributes: String) -> String {
    "<sound \(attributes)/>"
}

private func navigationScore(_ measures: [String]) throws -> MusicXMLScore {
    let body = measures.enumerated().map { "<measure number=\"\($0.offset + 1)\">\($0.element)</measure>" }.joined()
    return try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data("""
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1">\(body)</part></score-partwise>
    """.utf8))
}

@Test(arguments: [false, true], [false, true])
func mappedNavigationTargetsAtLeftAndRightBarlinesUseTheActualMusicalBoundary(segnoRight: Bool, codaRight: Bool) throws {
    let segno = "<barline location=\"\(segnoRight ? "right" : "left")\" segno=\"S\"><segno color=\"#FF0000\"/></barline>"
    let coda = "<barline location=\"\(codaRight ? "right" : "left")\" coda=\"C\"><coda color=\"#0000FF\"/></barline>"
    let source = try navigationScore([
        navigationAttributes + navigationNote("C") + (segnoRight ? segno : ""),
        (segnoRight ? "" : segno) + navigationNote("D") + navigationSound("tocoda=\"C\""),
        navigationNote("E") + navigationSound("dalsegno=\"S\""),
        navigationNote("F") + (codaRight ? coda : ""),
        (codaRight ? "" : coda) + navigationNote("G") + navigationSound("fine=\"yes\""),
        navigationNote("A"),
    ])
    let result = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
    #expect(result.approximationReason == nil)
    let score = result.score
    #expect(score.measures.map(\.sourceMeasureNumberToken) == ["1", "2", "3", "2", "5"])
    #expect(score.notes.compactMap(\.pianoMIDINote) == [60, 62, 64, 62, 67])
    #expect(score.notes.map(\.tick) == (0..<5).map { $0 * ScoreTimebase.ticksPerQuarter })
    #expect(Set(score.writtenBarlines.map(\.id)).count == score.writtenBarlines.count)
    for event in score.writtenBarlines {
        #expect(score.measures.contains { $0.occurrenceID == event.measureOccurrenceID })
        #expect(source.writtenBarlines.contains { $0.sourceMeasureID == event.sourceMeasureID
            && $0.sourceOrdinal == event.sourceOrdinal && $0.sourceElement == event.sourceElement })
    }
}

@Test
func mappedSourceJumpAtMeasureStartDoesNotPlayTheMeasureBeforeJumping() throws {
    let source = try navigationScore([
        navigationAttributes + navigationNote("C"),
        navigationSound("dacapo=\"yes\"") + navigationNote("D"),
        navigationNote("E"),
    ])
    let result = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
    #expect(result.approximationReason == nil)
    #expect(result.score.notes.compactMap(\.pianoMIDINote) == [60, 60, 62, 64])
}

@Test
func mappedPlaybackOnlyNamedNavigationDoesNotInventWrittenSymbols() throws {
    let source = try navigationScore([
        navigationAttributes + navigationSound("segno=\"S\"") + navigationNote("C"),
        navigationNote("D") + navigationSound("dalsegno=\"S\""),
        navigationNote("E"),
    ])
    let result = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
    #expect(result.approximationReason == nil)
    #expect(result.score.notes.compactMap(\.pianoMIDINote) == [60, 62, 60, 62, 64])
    #expect(result.score.writtenBarlines.isEmpty && result.score.writtenDirections.isEmpty)
}
