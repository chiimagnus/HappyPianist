import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

private struct HeadCase {
    let writtenType: String
    let duration: Int
    let declaration: String
    let expectedGlyph: String?
}

private func verifyExtendedHeads(_ cases: [HeadCase]) throws {
    let measures = cases.enumerated().map { index, item in
        let attributes = index == 0 ? "<attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes><barline location=\"left\"><repeat direction=\"forward\"/></barline>" : ""
        let repeatEnd = index == cases.count - 1 ? "<barline location=\"right\"><repeat direction=\"backward\"/></barline>" : ""
        return """
        <measure number="\(index+1)">\(attributes)
          <note><pitch><step>C</step><octave>5</octave></pitch><duration>\(item.duration)</duration><type>\(item.writtenType)</type>\(item.declaration)</note>
          \(repeatEnd)
        </measure>
        """
    }.joined(separator: "\n")
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1">\(measures)</part></score-partwise>
    """
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let control = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.replacingOccurrences(of: "<notehead[^>]*>[^<]*</notehead>", with: "", options: .regularExpression).utf8))
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
    let expandedControl = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: control)
    let plan = makeTestScorePerformancePlan(from: expanded)
    let controlPlan = makeTestScorePerformancePlan(from: expandedControl)
    #expect(plan.noteEvents == controlPlan.noteEvents)
    #expect(plan.tempoEvents == controlPlan.tempoEvents)
    #expect(plan.controllerEvents == controlPlan.controllerEvents)
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: plan, sourceScore: source, performedScore: expanded)
    let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection, measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 100_000, scrollTick: 0)
    let expected = cases.map(\.expectedGlyph)
    #expect(expanded.notes.count == 2 * cases.count)
    #expect(layout.items.map { $0.noteheadGlyphToken?.rawValue } == expected + expected)
    #expect(projection.fallbacks.count == cases.filter { $0.expectedGlyph == nil }.count)
    #expect(projection.fallbacks.allSatisfy { $0.reason == .unsupportedNoteheadToken && $0.placeholderPolicy == .reserveRhythmicSpace })
}

@Test func standardExtendedHeadsPreserveWrittenTypeAndFillAcrossRepeats() throws {
    // MusicXML's ten additional independently renderable shapes; variants from SMuFL.
    let shapes: [(String, [String])] = [
        ("slash", ["noteheadSlashVerticalEnds", "noteheadSlashWhiteHalf", "noteheadSlashWhiteWhole", "noteheadSlashWhiteDoubleWhole"]),
        ("circle dot", ["noteheadRoundWhiteWithDot", "noteheadRoundWhiteWithDot", "noteheadRoundWhiteWithDot", "noteheadRoundWhiteWithDot"]),
        ("do", ["noteShapeTriangleUpBlack", "noteShapeTriangleUpWhite", "noteShapeTriangleUpWhite", "noteShapeTriangleUpDoubleWhole"]),
        ("re", ["noteShapeMoonBlack", "noteShapeMoonWhite", "noteShapeMoonWhite", "noteShapeMoonDoubleWhole"]),
        ("mi", ["noteShapeDiamondBlack", "noteShapeDiamondWhite", "noteShapeDiamondWhite", "noteShapeDiamondDoubleWhole"]),
        ("fa", ["noteShapeTriangleRightBlack", "noteShapeTriangleRightWhite", "noteShapeTriangleRightWhite", "noteShapeTriangleRightDoubleWhole"]),
        ("fa up", ["noteShapeTriangleLeftBlack", "noteShapeTriangleLeftWhite", "noteShapeTriangleLeftWhite", "noteShapeTriangleLeftDoubleWhole"]),
        ("so", ["noteShapeRoundBlack", "noteShapeRoundWhite", "noteShapeRoundWhite", "noteShapeRoundDoubleWhole"]),
        ("la", ["noteShapeSquareBlack", "noteShapeSquareWhite", "noteShapeSquareWhite", "noteShapeSquareDoubleWhole"]),
        ("ti", ["noteShapeTriangleRoundBlack", "noteShapeTriangleRoundWhite", "noteShapeTriangleRoundWhite", "noteShapeTriangleRoundDoubleWhole"]),
    ]
    let types = [("quarter", 1), ("half", 2), ("whole", 4), ("breve", 8)]
    let cases = shapes.flatMap { shape, glyphs in
        types.enumerated().flatMap { index, rhythm in
            [nil, "yes", "no"].map { (filled: String?) -> HeadCase in
                let attribute = filled.map { " filled=\"\($0)\"" } ?? ""
                let expected = filled == "yes" ? glyphs[0] : (filled == "no" && index == 0 ? glyphs[1] : glyphs[index])
                return HeadCase(writtenType: rhythm.0, duration: rhythm.1,
                    declaration: "<notehead\(attribute)>\(shape)</notehead>", expectedGlyph: expected)
            }
        }
    }
    try verifyExtendedHeads(cases)
}

@Test func namedHeadsUseExactGlyphsRatherThanApproximationAcrossRepeats() throws {
    // Canonical standalone glyph names, not enclosure parts or cluster fragments.
    let names = """
    noteheadDoubleWhole noteheadDoubleWholeSquare noteheadWhole noteheadHalf
    noteheadBlack noteheadNull noteheadXDoubleWhole noteheadXWhole
    noteheadXHalf noteheadXBlack noteheadXOrnate noteheadXOrnateEllipse
    noteheadPlusDoubleWhole noteheadPlusWhole noteheadPlusHalf noteheadPlusBlack
    noteheadCircleXDoubleWhole noteheadCircleXWhole noteheadCircleXHalf noteheadCircleX
    noteheadDoubleWholeWithX noteheadWholeWithX noteheadHalfWithX noteheadVoidWithX
    noteheadSquareWhite noteheadSquareBlack noteheadTriangleUpDoubleWhole noteheadTriangleUpWhole
    noteheadTriangleUpHalf noteheadTriangleUpWhite noteheadTriangleUpBlack noteheadTriangleLeftWhite
    noteheadTriangleLeftBlack noteheadTriangleRightWhite noteheadTriangleRightBlack noteheadTriangleDownDoubleWhole
    noteheadTriangleDownWhole noteheadTriangleDownHalf noteheadTriangleDownWhite noteheadTriangleDownBlack
    noteheadTriangleUpRightWhite noteheadTriangleUpRightBlack noteheadMoonWhite noteheadMoonBlack
    noteheadTriangleRoundDownWhite noteheadTriangleRoundDownBlack noteheadParenthesis noteheadSlashedBlack1
    noteheadSlashedBlack2 noteheadSlashedHalf1 noteheadSlashedHalf2 noteheadSlashedWhole1
    noteheadSlashedWhole2 noteheadSlashedDoubleWhole1 noteheadSlashedDoubleWhole2 noteheadDiamondDoubleWhole
    noteheadDiamondWhole noteheadDiamondHalf noteheadDiamondHalfWide noteheadDiamondBlack
    noteheadDiamondBlackWide noteheadDiamondWhite noteheadDiamondWhiteWide noteheadDiamondDoubleWholeOld
    noteheadDiamondWholeOld noteheadDiamondHalfOld noteheadDiamondBlackOld noteheadDiamondHalfFilled
    noteheadCircledBlack noteheadCircledHalf noteheadCircledWhole noteheadCircledDoubleWhole
    noteheadCircledBlackLarge noteheadCircledHalfLarge noteheadCircledWholeLarge noteheadCircledDoubleWholeLarge
    noteheadCircledXLarge noteheadLargeArrowUpDoubleWhole noteheadLargeArrowUpWhole noteheadLargeArrowUpHalf
    noteheadLargeArrowUpBlack noteheadLargeArrowDownDoubleWhole noteheadLargeArrowDownWhole noteheadLargeArrowDownHalf
    noteheadLargeArrowDownBlack noteheadCircleSlash noteheadHeavyX noteheadHeavyXHat
    noteheadWholeFilled noteheadHalfFilled noteheadDiamondOpen noteheadSlashVerticalEnds
    noteheadSlashHorizontalEnds noteheadSlashWhiteWhole noteheadSlashWhiteHalf noteheadSlashDiamondWhite
    noteheadSlashVerticalEndsSmall noteheadSlashX noteheadSlashVerticalEndsMuted noteheadSlashHorizontalEndsMuted
    noteheadSlashWhiteMuted noteheadSlashWhiteDoubleWhole noteheadRoundBlackLarge noteheadRoundWhiteLarge
    noteheadRoundWhiteWithDotLarge noteheadRoundBlack noteheadRoundWhite noteheadRoundWhiteWithDot
    noteheadRoundBlackSlashedLarge noteheadRoundWhiteSlashedLarge noteheadRoundBlackSlashed noteheadRoundWhiteSlashed
    noteheadSquareBlackLarge noteheadSquareBlackWhite noteheadRoundBlackDoubleSlashed noteheadRoundWhiteDoubleSlashed
    noteShapeRoundWhite noteShapeRoundBlack noteShapeSquareWhite noteShapeSquareBlack
    noteShapeTriangleRightWhite noteShapeTriangleRightBlack noteShapeTriangleLeftWhite noteShapeTriangleLeftBlack
    noteShapeDiamondWhite noteShapeDiamondBlack noteShapeTriangleUpWhite noteShapeTriangleUpBlack
    noteShapeMoonWhite noteShapeMoonBlack noteShapeTriangleRoundWhite noteShapeTriangleRoundBlack
    noteShapeKeystoneWhite noteShapeKeystoneBlack noteShapeQuarterMoonWhite noteShapeQuarterMoonBlack
    noteShapeIsoscelesTriangleWhite noteShapeIsoscelesTriangleBlack noteShapeMoonLeftWhite noteShapeMoonLeftBlack
    noteShapeArrowheadLeftWhite noteShapeArrowheadLeftBlack noteShapeTriangleRoundLeftWhite noteShapeTriangleRoundLeftBlack
    noteShapeRoundDoubleWhole noteShapeSquareDoubleWhole noteShapeTriangleRightDoubleWhole noteShapeTriangleLeftDoubleWhole
    noteShapeDiamondDoubleWhole noteShapeTriangleUpDoubleWhole noteShapeMoonDoubleWhole noteShapeTriangleRoundDoubleWhole
    noteShapeKeystoneDoubleWhole noteShapeQuarterMoonDoubleWhole noteShapeIsoscelesTriangleDoubleWhole noteShapeMoonLeftDoubleWhole
    noteShapeArrowheadLeftDoubleWhole noteShapeTriangleRoundLeftDoubleWhole
    """.split(whereSeparator: \.isWhitespace).map(String.init)
    #expect(names.count == 158)
    let cases = names.map {
        HeadCase(writtenType: "quarter", duration: 1,
            declaration: "<notehead smufl=\"\($0)\">other</notehead>", expectedGlyph: $0)
    } + [
        HeadCase(writtenType: "quarter", duration: 1, declaration: "<notehead smufl=\"noteheadDiamondBlackWide\">diamond</notehead>", expectedGlyph: "noteheadDiamondBlackWide"),
        HeadCase(writtenType: "quarter", duration: 1, declaration: "<notehead smufl=\"noteheadUnknown\">other</notehead>", expectedGlyph: nil),
        HeadCase(writtenType: "quarter", duration: 1, declaration: "<notehead smufl=\"gClef\">other</notehead>", expectedGlyph: nil),
        HeadCase(writtenType: "quarter", duration: 1, declaration: "<notehead>other</notehead>", expectedGlyph: nil)
    ]
    try verifyExtendedHeads(cases)
}
