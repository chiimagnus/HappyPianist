import Foundation
import MusicXML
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
    return try MusicXMLParser(ticksPerQuarter: 3840).parse(data: Data("""
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1">\(body)</part></score-partwise>
    """.utf8))
}

@Test(arguments: [false, true], [false, true])
func navigationTargetsAtLeftAndRightBarlinesUseTheActualMusicalBoundary(segnoRight: Bool, codaRight: Bool) throws {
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
    #expect(score.notes.compactMap(\.writtenPitch?.step) == ["C", "D", "E", "D", "G"])
    #expect(score.notes.map(\.tick) == (0..<5).map { $0 * 3840 })
    #expect(Set(score.writtenBarlines.map(\.id)).count == score.writtenBarlines.count)
    for event in score.writtenBarlines {
        #expect(score.measures.contains { $0.occurrenceID == event.measureOccurrenceID })
        #expect(source.writtenBarlines.contains { $0.sourceMeasureID == event.sourceMeasureID
            && $0.sourceOrdinal == event.sourceOrdinal && $0.sourceElement == event.sourceElement })
    }
}

@Test(arguments: ["yes", "no"])
func explicitAfterJumpControlsActualRepeatVisits(afterJump: String) throws {
    let source = try navigationScore([
        "<barline location=\"left\"><repeat direction=\"forward\"/></barline>" + navigationAttributes + navigationNote("C"),
        navigationNote("D") + "<barline><repeat direction=\"backward\" after-jump=\"\(afterJump)\"/></barline>",
        navigationNote("E") + navigationSound("dacapo=\"yes\""),
        navigationNote("F") + navigationSound("fine=\"yes\""),
        navigationNote("G"),
    ])
    let result = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
    #expect(result.approximationReason == nil)
    let second = afterJump == "yes" ? ["1", "2", "1", "2"] : ["1", "2"]
    #expect(result.score.measures.map(\.sourceMeasureNumberToken) == ["1", "2", "1", "2", "3"] + second + ["3", "4"])
    #expect(result.score.notes.count == result.score.measures.count)
}

@Test
func explicitTimeOnlyAndImpliedForwardRepeatShareTheSourceTraversal() throws {
    let source = try navigationScore([
        navigationAttributes + navigationNote("C"),
        navigationSound("forward-repeat=\"yes\"") + navigationNote("D"),
        navigationNote("E") + navigationSound("dalsegno=\"S\" time-only=\"2\"")
            + "<barline><repeat direction=\"backward\" after-jump=\"no\"/></barline>",
        navigationNote("F"),
    ].enumerated().map { $0.offset == 0
        ? "<barline location=\"left\" segno=\"S\"><segno/></barline>" + $0.element : $0.element })
    let result = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
    #expect(result.approximationReason == nil)
    #expect(result.score.measures.map(\.sourceMeasureNumberToken) == ["1", "2", "3", "2", "3", "1", "2", "3", "4"])
    #expect(result.score.writtenBarlines.filter { $0.sourceElement?.children.contains { $0.name == "repeat" } == true }.count == 3)
    #expect(result.score.writtenBarlines.filter { $0.sourceElement?.children.contains { $0.name == "segno" } == true }.count == 2)
}

@Test
func sourceJumpAtMeasureStartDoesNotPlayTheMeasureBeforeJumping() throws {
    let source = try navigationScore([
        navigationAttributes + navigationNote("C"),
        navigationSound("dacapo=\"yes\"") + navigationNote("D"),
        navigationNote("E"),
    ])
    let result = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
    #expect(result.approximationReason == nil)
    #expect(result.score.notes.compactMap(\.writtenPitch?.step) == ["C", "C", "D", "E"])
}

@Test
func unsupportedInteriorNavigationNeverPretendsToLandAtTheMeasureStart() throws {
    let source = try navigationScore([
        navigationAttributes.replacingOccurrences(of: "<beats>1</beats>", with: "<beats>2</beats>") + navigationNote("C") + "<barline location=\"middle\" segno=\"S\"><segno/></barline>" + navigationNote("D"),
        navigationAttributes + navigationNote("E") + navigationSound("dalsegno=\"S\""),
    ])
    let result = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
    #expect(result.approximationReason != nil)
    #expect(result.score == source)
}

@Test(arguments: ["missing", "ambiguous", "glyph-only", "interior-instruction", "numeric-fine", "jump-limit"])
func unresolvedNavigationNeverCommitsAPartiallyTraversedScore(caseName: String) throws {
    let target = "<barline location=\"left\" segno=\"S\"><segno/></barline>"
    var first = target + navigationAttributes + navigationNote("C")
    var second = navigationNote("D") + navigationSound("dalsegno=\"S\"")
    var third = navigationNote("E")
    var expected = "structure-expansion-unresolved-navigation-target"
    var jumpLimit = 64
    switch caseName {
    case "missing":
        first = navigationAttributes + navigationNote("C")
    case "ambiguous":
        third = target + third
    case "glyph-only":
        first = "<barline location=\"left\"><segno/></barline>" + navigationAttributes + navigationNote("C")
    case "interior-instruction":
        second = navigationAttributes.replacingOccurrences(of: "<beats>1</beats>", with: "<beats>2</beats>")
            + navigationNote("D") + navigationSound("dalsegno=\"S\"") + navigationNote("F")
        third = navigationAttributes + third
        expected = "structure-expansion-interior-navigation"
    case "numeric-fine":
        third += navigationSound("fine=\"2\"")
        expected = "structure-expansion-unsupported-fine-duration"
    default:
        jumpLimit = 0
        expected = "structure-expansion-jump-limit"
    }
    let source = try navigationScore([first, second, third])
    let result = MusicXMLStructureExpander(maxJumps: jumpLimit).expandStructureIfPossible(score: source)
    #expect(result.approximationReason == expected)
    #expect(result.score == source)
}

@Test
func playbackOnlyNamedNavigationDoesNotInventWrittenSymbols() throws {
    let source = try navigationScore([
        navigationAttributes + navigationSound("segno=\"S\"") + navigationNote("C"),
        navigationNote("D") + navigationSound("dalsegno=\"S\""),
        navigationNote("E"),
    ])
    let result = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
    #expect(result.approximationReason == nil)
    #expect(result.score.notes.compactMap(\.writtenPitch?.step) == ["C", "D", "C", "D", "E"])
    #expect(result.score.writtenBarlines.isEmpty && result.score.writtenDirections.isEmpty)
}
