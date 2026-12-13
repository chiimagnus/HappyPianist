import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func writtenPointColorsSurviveRepeatsWithoutChangingPlacementOrPerformance() throws {
    let colors: [(String?, UInt32?)] = [
        (nil, nil), ("#FF0000", 0xffff0000), ("#0000FF", 0xff0000ff),
        ("#80FF0000", 0x80ff0000), ("#00FF0000", 0x00ff0000), ("invalid", nil)
    ]
    let service = GrandStaffNotationLayoutService()
    for side in ["above", "below"] {
        for rest in [false, true] {
            func snapshot(_ color: String?) throws -> (ScorePerformancePlan, [GrandStaffNotationMark]) {
                let attrs = color.map { " color=\"\($0)\"" } ?? ""
                let placement = " placement=\"\(side)\""
                let bodies = [
                    "<fermata type=\"\(side == "above" ? "upright" : "inverted")\"\(attrs)>double-angled</fermata>",
                    "<articulations><accent\(placement)\(attrs)/></articulations>",
                    "<articulations><breath-mark\(placement)\(attrs)>comma</breath-mark></articulations>",
                    "<articulations><caesura\(placement)\(attrs)>curved</caesura></articulations>",
                    "<ornaments><turn\(placement)\(attrs)/></ornaments>",
                    "<ornaments><mordent\(placement)\(attrs) long=\"yes\" approach=\"above\" departure=\"below\"/></ornaments>",
                    "<accidental-mark\(placement)\(attrs) parentheses=\"yes\" bracket=\"yes\">sharp</accidental-mark>",
                    "<ornaments><turn\(placement) color=\"#0000FF\"/><accidental-mark\(placement)\(attrs)>sharp</accidental-mark></ornaments>"
                ]
                let xml = """
                    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                    <part id="P1"><measure number="1"><attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
                    <barline location="left"><repeat direction="forward"/></barline>
                    \(bodies.map { body in "<note>\(rest ? "<rest/>" : "<pitch><step>G</step><octave>4</octave></pitch>")<duration>1</duration><type>quarter</type><notations>\(body)</notations></note>" }.joined())
                    <note><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
                    <barline location="right"><repeat direction="backward"/></barline></measure></part></score-partwise>
                    """
                let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
                let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
                let plan = makeTestScorePerformancePlan(from: expanded)
                let projection = try ScoreNotationProjection(sourceScore: source)
                    .associatingPerformance(plan: plan, sourceScore: source, performedScore: expanded)
                #expect(projection.fallbacks.isEmpty)
                let layout = service.makeLayout(projection: projection, measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure),
                    viewportWidthStaffSpaces: 2_000, scrollTick: 0)
                let marks = layout.marks.filter { mark in
                    switch mark.kind {
                    case .fermata, .articulation, .ornament, .accidentalMark: true
                    default: false
                    }
                }
                #expect(marks.count == 16)
                #expect(marks.allSatisfy { $0.placement == (side == "above" ? .above : .below) })
                return (plan, marks)
            }

            let (referencePlan, referenceMarks) = try snapshot(nil)
            for (color, expected) in colors {
                let (plan, marks) = try snapshot(color)
                #expect(plan.noteEvents == referencePlan.noteEvents)
                #expect(plan.tempoEvents == referencePlan.tempoEvents)
                #expect(plan.controllerEvents == referencePlan.controllerEvents)
                #expect(marks.map(\.id) == referenceMarks.map(\.id))
                for (mark, reference) in zip(marks, referenceMarks) {
                    #expect(mark.glyphToken == reference.glyphToken)
                    #expect(mark.measuredInkBounds == reference.measuredInkBounds)
                    #expect(mark.xPosition == reference.xPosition)
                    #expect(mark.collisionLevel == reference.collisionLevel)
                    if let ink = mark.ornamentInk, !ink.accidentals.isEmpty {
                        #expect(mark.writtenARGB == 0xff0000ff)
                        #expect(ink.accidentals.map { $0.ink.argb } == [expected])
                        #expect(ink.accidentals.map(\.x) == reference.ornamentInk?.accidentals.map(\.x))
                        #expect(ink.accidentals.map(\.y) == reference.ornamentInk?.accidentals.map(\.y))
                    } else {
                        #expect(mark.writtenARGB == expected)
                    }
                }
            }
        }
    }
}
