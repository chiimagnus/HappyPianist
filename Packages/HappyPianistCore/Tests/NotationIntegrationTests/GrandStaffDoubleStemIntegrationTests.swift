import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func explicitDoubleStemSurvivesRepeatsWithoutDuplicatingSound() throws {
    let parser = MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter)
    let expander = MusicXMLStructureExpander()
    let service = GrandStaffNotationLayoutService()
    for staff in [1, 2] {
        for (type, duration) in [("quarter", 4), ("eighth", 2), ("half", 8)] {
            for chord in [false, true] {
                func snapshot(_ direction: String, _ attributes: String = "", hidden: Bool = false) throws -> (ScoreNotationProjection, GrandStaffNotationLayout, ScorePerformancePlan) {
                    let body = hidden ? " print-object=\"no\" print-spacing=\"no\"" : ""
                    let octave = staff == 1 ? 5 : 3
                    let notes = [("C", ""), ("G", "<chord/>")].prefix(chord ? 2 : 1).map { pitch, chordTag in
                        "<note\(body)>\(chordTag)<pitch><step>\(pitch)</step><octave>\(octave)</octave></pitch><duration>\(duration)</duration><voice>1</voice><type>\(type)</type><stem\(attributes)>\(direction)</stem><staff>\(staff)</staff></note>"
                    }.joined()
                    let xml = """
                    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                    <part id="P1"><measure number="1" implicit="yes"><attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
                    <barline location="left"><repeat direction="forward"/></barline>
                    \(notes)
                    <barline location="right"><repeat direction="backward"/></barline>
                    </measure></part></score-partwise>
                    """
                    let source = try parser.parse(data: Data(xml.utf8))
                    let performed = expander.expandRepeatAndEndingIfPossible(score: source)
                    let plan = makeTestScorePerformancePlan(from: performed)
                    let projection = try ScoreNotationProjection(sourceScore: source)
                        .associatingPerformance(plan: plan, sourceScore: source, performedScore: performed)
                    return (projection, service.makeLayout(projection: projection, measureSpans: performed.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 240, scrollTick: 0), plan)
                }
                let (projection, double, plan) = try snapshot("double")
                let (_, up, upPlan) = try snapshot("up")
                let (_, down, downPlan) = try snapshot("down")
                let (_, none, nonePlan) = try snapshot("none")
                #expect(plan.noteEvents == upPlan.noteEvents)
                #expect(plan.noteEvents == downPlan.noteEvents)
                #expect(plan.noteEvents == nonePlan.noteEvents)
                #expect(double.chords.count == 2)
                #expect(double.items.count == (chord ? 4 : 2))
                #expect(projection.sourceNotes.count == (chord ? 2 : 1))
                #expect(double != up)
                #expect(double != down)
                #expect(double != none)
                for shape in double.chords {
                    let opposite = try #require(shape.oppositeStem)
                    #expect(opposite.direction != shape.stem.direction)
                    #expect(opposite.startItemID == shape.stem.endItemID)
                    #expect(opposite.endItemID == shape.stem.startItemID)
                    #expect(opposite.xOffset != shape.stem.xOffset)
                }
                #expect(up.chords.allSatisfy { $0.oppositeStem == nil })
                #expect(down.chords.allSatisfy { $0.oppositeStem == nil })
                #expect(none.chords.allSatisfy { !$0.stem.isVisible })
                let (_, colored, coloredPlan) = try snapshot("double", " color=\"#FF0000\"")
                #expect(colored != double)
                #expect(colored.chords.allSatisfy { $0.stem.written?.argb == 0xFFFF0000 &&
                    $0.oppositeStem?.written?.argb == 0xFFFF0000 })
                #expect(coloredPlan.noteEvents == plan.noteEvents)
                let (_, hidden, hiddenPlan) = try snapshot("double", hidden: true)
                let (_, hiddenNone, _) = try snapshot("none", hidden: true)
                #expect(hidden == hiddenNone)
                #expect(hiddenPlan.noteEvents == plan.noteEvents)
            }
        }
    }
}

@Test
func explicitRestStemletChangesWrittenGeometryWithoutChangingSound() throws {
    let parser = MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter)
    let expander = MusicXMLStructureExpander()
    let service = GrandStaffNotationLayoutService()
    for staff in [1, 2] {
        for direction in ["up", "down"] {
            func snapshot(_ restStem: String, hidden: Bool = false) throws -> (GrandStaffNotationLayout, ScorePerformancePlan) {
                let octave = staff == 1 ? 5 : 3
                let body = hidden ? " print-object=\"no\" print-spacing=\"no\"" : ""
                let xml = """
                <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                <part id="P1"><measure number="1"><attributes><divisions>8</divisions><time><beats>3</beats><beat-type>8</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
                <barline location="left"><repeat direction="forward"/></barline>
                <note><pitch><step>C</step><octave>\(octave)</octave></pitch><duration>4</duration><voice>1</voice><type>eighth</type><stem>\(direction)</stem><staff>\(staff)</staff><beam number="1">begin</beam></note>
                <note\(body)><rest/><duration>4</duration><voice>1</voice><type>eighth</type>\(restStem)<staff>\(staff)</staff><beam number="1">continue</beam></note>
                <note><pitch><step>D</step><octave>\(octave)</octave></pitch><duration>4</duration><voice>1</voice><type>eighth</type><stem>\(direction)</stem><staff>\(staff)</staff><beam number="1">end</beam></note>
                <barline location="right"><repeat direction="backward"/></barline>
                </measure></part></score-partwise>
                """
                let source = try parser.parse(data: Data(xml.utf8))
                let performed = expander.expandRepeatAndEndingIfPossible(score: source)
                let plan = makeTestScorePerformancePlan(from: performed)
                let projection = try ScoreNotationProjection(sourceScore: source)
                    .associatingPerformance(plan: plan, sourceScore: source, performedScore: performed)
                return (service.makeLayout(projection: projection, measureSpans: performed.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 240, scrollTick: 0), plan)
            }
            let (plain, plan) = try snapshot("")
            let (stemlet, stemletPlan) = try snapshot("<stem>\(direction)</stem>")
            let (colored, coloredPlan) = try snapshot("<stem color=\"#FF0000\">\(direction)</stem>")
            let (none, nonePlan) = try snapshot("<stem>none</stem>")
            #expect(plain.rests.count == 2)
            #expect(plain.beams.count == 2)
            #expect(stemlet.rests != plain.rests)
            #expect(colored.rests != stemlet.rests)
            #expect(colored.items.count == 4)
            #expect(colored.chords.count == 4)
            #expect(colored.beams.map(\.chordIDs) == plain.beams.map(\.chordIDs))
            for rest in colored.rests {
                let shaft = try #require(rest.stemlets.first)
                #expect(rest.stemlets.count == 1)
                #expect(shaft.direction == (direction == "up" ? .up : .down))
                #expect(shaft.written?.argb == 0xFFFF0000)
                let beam = try #require(colored.beams.first { $0.id == shaft.beamID })
                #expect(beam.chordIDs.count == 2)
                #expect(!beam.chordIDs.contains(rest.id))
            }
            #expect(none.rests == plain.rests)
            #expect(stemletPlan.noteEvents == plan.noteEvents)
            #expect(coloredPlan.noteEvents == plan.noteEvents)
            #expect(nonePlan.noteEvents == plan.noteEvents)
            let (hidden, hiddenPlan) = try snapshot("<stem color=\"#FF0000\">\(direction)</stem>", hidden: true)
            let (hiddenPlain, _) = try snapshot("", hidden: true)
            #expect(hidden == hiddenPlain)
            #expect(hiddenPlan.noteEvents == plan.noteEvents)
        }
    }
}
