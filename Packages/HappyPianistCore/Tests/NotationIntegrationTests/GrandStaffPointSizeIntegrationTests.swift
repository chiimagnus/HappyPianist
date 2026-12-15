import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func writtenPointFontSizesScaleInkButNotAbsoluteAnchorsOrPlayback() throws {
    let metrics = GrandStaffEngravingMetrics()
    let service = GrandStaffNotationLayoutService()
    for staff in [1, 2] {
        for rest in [false, true] {
            for below in [false, true] {
                let side = below ? "below" : "above"
                func snapshot(_ fontSize: String?) throws -> (ScorePerformancePlan, GrandStaffNotationLayout) {
                    let size = fontSize.map { " font-size=\"\($0)\"" } ?? ""
                    let position = " default-x=\"20\" default-y=\"65\""
                    let a = position + size
                    let p = " placement=\"\(side)\""
                    let bodies = [
                        "<fermata type=\"\(below ? "inverted" : "upright")\"\(a)>double-angled</fermata>",
                        "<articulations><accent\(p)\(a)/></articulations>",
                        "<articulations><breath-mark\(p)\(a)>comma</breath-mark></articulations>",
                        "<articulations><caesura\(p)\(a)>curved</caesura></articulations>",
                        "<ornaments><turn\(p)\(a)/></ornaments>",
                        "<ornaments><mordent\(p)\(a) long=\"yes\" approach=\"above\" departure=\"below\"/></ornaments>",
                        "<accidental-mark\(p)\(a) size=\"cue\" parentheses=\"yes\">sharp</accidental-mark>",
                        "<ornaments><turn\(p)\(position)/><accidental-mark\(p)\(a) size=\"cue\" parentheses=\"yes\">flat</accidental-mark></ornaments>",
                        "<ornaments><delayed-turn\(p)\(a)/></ornaments>"
                    ]
                    let notes = bodies.map { body in
                        "<note>\(rest ? "<rest/>" : "<pitch><step>G</step><octave>\(staff == 1 ? 4 : 2)</octave></pitch>")<duration>1</duration><type>quarter</type>\(rest ? "" : "<stem>none</stem>")<staff>\(staff)</staff><notations>\(body)</notations></note>"
                    }.joined()
                    let xml = """
                    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                    <part id="P1"><measure number="1"><attributes><divisions>1</divisions><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
                    <barline location="left"><repeat direction="forward"/></barline>\(notes)
                    <note><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff></note><barline location="right"><repeat direction="backward"/></barline></measure></part></score-partwise>
                    """
                    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
                    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: score)
                    let plan = makeTestScorePerformancePlan(from: expanded)
                    let projection = try ScoreNotationProjection(sourceScore: score)
                        .associatingPerformance(plan: plan, sourceScore: score, performedScore: expanded)
                    #expect(projection.fallbacks.isEmpty)
                    return (plan, service.makeLayout(projection: projection, measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure),
                        viewportWidthStaffSpaces: 2_000, scrollTick: 0))
                }
                func marks(_ layout: GrandStaffNotationLayout) -> [GrandStaffNotationMark] {
                    layout.marks.filter { mark in
                        switch mark.kind {
                        case .fermata, .articulation, .ornament, .accidentalMark: true
                        default: false
                        }
                    }
                }
                func measuredInk(_ mark: GrandStaffNotationMark) throws -> GrandStaffGlyphBounds {
                    if let accidental = mark.ornamentInk?.accidentals.first { return accidental.ink.bounds }
                    return try #require(mark.pointInkBounds(metrics: metrics))
                }
                let (referencePlan, reference) = try snapshot(nil)
                let baseline = marks(reference)
                #expect(baseline.count == 18)
                for (size, ratio) in [("4.5", 0.5), ("9", 1.0), ("18", 2.0), ("xx-small", 0.6),
                    ("x-small", 0.75), ("small", 0.85), ("medium", 1.0), ("large", 1.2),
                    ("x-large", 1.44), ("xx-large", 1.73), ("0", 0.0), ("invalid", 1.0)] {
                    let (plan, layout) = try snapshot(size)
                    #expect(plan.noteEvents == referencePlan.noteEvents)
                    #expect(plan.tempoEvents == referencePlan.tempoEvents)
                    #expect(plan.controllerEvents == referencePlan.controllerEvents)
                    let scaled = marks(layout)
                    #expect(scaled.map(\.id) == baseline.map(\.id))
                    for (original, changed) in zip(baseline, scaled) {
                        let a = try measuredInk(original), b = try measuredInk(changed)
                        #expect(abs(b.width - a.width * ratio) < 1e-8)
                        #expect(abs(b.height - a.height * ratio) < 1e-8)
                        #expect(changed.writtenXOffset == original.writtenXOffset)
                        #expect(changed.pointBaselineFromStaffBottom(metrics: metrics) == original.pointBaselineFromStaffBottom(metrics: metrics))
                        if let a = original.ornamentInk, let b = changed.ornamentInk, let left = a.accidentals.first, let right = b.accidentals.first {
                            #expect(a.scale == b.scale)
                            #expect(left.x == right.x && left.y == right.y)
                        }
                    }
                }
            }
        }
    }
}
