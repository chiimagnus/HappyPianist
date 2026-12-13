import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func allRestDisplayOctavesAndStepsUseTheActiveClefInsteadOfSoundingPitch() throws {
    let steps = ["C", "D", "E", "F", "G", "A", "B"]
    let clefs: [(String, Int, Int, Int)] = [("G", 2, 1, 30), ("F", 4, 2, 18), ("C", 3, 1, 24)]
    let positions = (0...9).flatMap { octave in steps.enumerated().map { ($0.element, octave, octave * 7 + $0.offset) } }
    let measures = clefs.enumerated().map { index, clef in
        let (sign, line, staff, _) = clef
        let notes = positions.map { step, octave, _ in
            "<note><rest><display-step>\(step)</display-step><display-octave>\(octave)</display-octave></rest><duration>1</duration><voice>\(staff)</voice><type>quarter</type><staff>\(staff)</staff></note>"
        }.joined()
        return """
        <measure number="\(index + 1)"><attributes><divisions>1</divisions><time><beats>70</beats><beat-type>4</beat-type></time>
        <staves>2</staves><clef number="\(staff)"><sign>\(sign)</sign><line>\(line)</line></clef></attributes>\(notes)</measure>
        """
    }.joined()
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1">\(measures)</part></score-partwise>
    """
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let plan = makeTestScorePerformancePlan(from: score)
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: plan, sourceScore: score, performedScore: score)
    let service = GrandStaffNotationLayoutService()
    let layout = service.makeLayout(projection: projection, measureSpans: score.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 10_000)
    let expected = clefs.flatMap { clef in positions.map { $0.2 - clef.3 } }
    #expect(layout.rests.count == 210)
    #expect(layout.rests.map(\.staffStep) == expected)
    #expect(layout.rests.map(\.staffNumber) == clefs.flatMap { clef in Array(repeating: clef.2, count: 70) })
    #expect(projection.sourceNotes.map(\.appearance.restDisplayPosition) == score.notes.map { MusicXMLCoreMapping.noteAppearance($0.appearance).restDisplayPosition })
    #expect(projection.fallbacks.isEmpty)
    #expect(layout.items.isEmpty)
    #expect(plan.noteEvents.isEmpty)
    #expect(layout.rests.allSatisfy { $0.xPosition.isFinite })
}

@Test
func restPositionAndAttachedFermataFollowWholeMeasureCenterAndRepeatIdentity() throws {
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time>
    <clef><sign>G</sign><line>2</line></clef></attributes>
    <barline location="left"><repeat direction="forward"/></barline>
    <note><rest measure="yes"><display-step>A</display-step><display-octave>5</display-octave></rest><duration>4</duration><voice>1</voice><notations><fermata type="upright">square</fermata></notations></note>
    <barline location="right"><repeat direction="backward"/></barline></measure></part></score-partwise>
    """
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
    let plan = makeTestScorePerformancePlan(from: expanded)
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: plan, sourceScore: source, performedScore: expanded)
    let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection, measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure),
        viewportWidthStaffSpaces: 240, scrollTick: 0)
    let signs = layout.marks.filter { $0.kind == .fermata }
    #expect(layout.rests.count == 2 && signs.count == 2)
    #expect(Set(signs.map(\.id)).count == 2)
    #expect(layout.rests.map(\.staffStep) == [10, 10])
    #expect(layout.rests.map(\.glyphToken) == [.restWholeLegerLine, .restWholeLegerLine])
    #expect(signs.map(\.attachedRestID) == layout.rests.map { Optional($0.id) })
    #expect(signs.map(\.xPosition) == layout.rests.map(\.xPosition))
    #expect(signs.map(\.minimumStaffStep) == [10, 10])
    #expect(layout.rests.first?.xPosition ?? 0 > 0.5)
    #expect(plan.noteEvents.isEmpty)
    let malformed = xml.replacingOccurrences(of: "<display-octave>5</display-octave>", with: "<display-octave>100</display-octave>")
    let invalid = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(malformed.utf8))
    let invalidProjection = try ScoreNotationProjection(sourceScore: invalid)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: invalid), sourceScore: invalid, performedScore: invalid)
    #expect(invalidProjection.fallbacks.map(\.reason) == [.invalidRestDisplayPosition])
    let invalidLayout = GrandStaffNotationLayoutService().makeLayout(projection: invalidProjection, measureSpans: invalid.measures.map(MusicXMLCoreMapping.measure))
    #expect(invalidLayout.rests.first?.staffStep == 6)
    #expect(invalidLayout.rests.first?.glyphToken == .restWhole)
}
