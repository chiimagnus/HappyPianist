import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func noteColorInheritsIntoWrittenComponentsWithoutChangingPerformance() throws {
    let parser = MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter)
    let expander = MusicXMLStructureExpander()
    let service = GrandStaffNotationLayoutService()
    for staff in [1, 2] {
        for isRest in [false, true] {
            func snapshot(parent: String?, component: String?, hidden: Bool = false,
                          printDots: Bool = true, explicitStem: Bool = true) throws
                -> (GrandStaffNotationLayout, ScorePerformancePlan)
            {
                let pitch = "<pitch><step>F</step><alter>1</alter><octave>\(staff == 1 ? 5 : 3)</octave></pitch>"
                let body = isRest ? "<rest/>" : pitch
                let parentAttr = parent.map { " color=\"\($0)\"" } ?? ""
                let childAttr = component.map { " color=\"\($0)\"" } ?? ""
                let visibility = hidden ? " print-object=\"no\" print-spacing=\"no\"" : ""
                let accidental = isRest ? "" : "<accidental\(childAttr)>sharp</accidental>"
                let stem = explicitStem ? "<stem\(childAttr)>up</stem>" : ""
                let head = isRest ? "" : "<notehead\(childAttr)>normal</notehead>"
                let xml = """
                <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                <part id="P1"><measure number="1" implicit="yes"><attributes><divisions>8</divisions><time><beats>3</beats><beat-type>8</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
                <barline location="left"><repeat direction="forward"/></barline>
                <note\(parentAttr)\(visibility) print-dot="\(printDots ? "yes" : "no")">\(body)<duration>6</duration><voice>1</voice><type>eighth</type><dot\(childAttr)/>\(accidental)\(stem)\(head)<staff>\(staff)</staff></note>
                <barline location="right"><repeat direction="backward"/></barline>
                </measure></part></score-partwise>
                """
                let source = try parser.parse(data: Data(xml.utf8))
                let performed = expander.expandRepeatAndEndingIfPossible(score: source)
                let plan = makeTestScorePerformancePlan(from: performed)
                let projection = try ScoreNotationProjection(sourceScore: source)
                    .associatingPerformance(plan: plan, sourceScore: source, performedScore: performed)
                #expect(source.notes[0].appearance.note.sourceAttributes.sourceValue(for: "color") == parent)
                #expect(projection.sourceNotes[0].appearance == MusicXMLCoreMapping.noteAppearance(source.notes[0].appearance))
                #expect(performed.notes.map(\.appearance) == source.notes.map(\.appearance) + source.notes.map(\.appearance))
                return (service.makeLayout(projection: projection, measureSpans: performed.measures.map(MusicXMLCoreMapping.measure),
                    viewportWidthStaffSpaces: 240, scrollTick: 0), plan)
            }
            let (plain, plan) = try snapshot(parent: nil, component: nil)
            for (parent, inherited) in [("#FF0000", UInt32(0xFFFF0000)), ("#8000FF00", 0x8000FF00), ("#000000FF", 0x000000FF)] {
                for (child, childARGB) in [(nil, nil), ("#0000FF", UInt32(0xFF0000FF)), ("#00000000", 0x00000000), ("#invalid", nil)] as [(String?, UInt32?)] {
                    for explicitStem in [false, true] where child == nil || explicitStem {
                        let (layout, styledPlan) = try snapshot(parent: parent, component: child, explicitStem: explicitStem)
                        let expected = childARGB ?? inherited
                        #expect(styledPlan.noteEvents == plan.noteEvents)
                        #expect(layout != plain)
                        if isRest {
                            #expect(layout.rests.count == 2)
                            #expect(layout.rests.allSatisfy { $0.argb == inherited })
                            #expect(layout.rests.allSatisfy { $0.augmentationDots.first?.argb == expected })
                            if explicitStem {
                                #expect(layout.rests.allSatisfy { $0.stemlets.first?.written?.argb == expected })
                            }
                        } else {
                            #expect(layout.items.count == 2 && layout.chords.count == 2)
                            #expect(layout.items.allSatisfy {
                                $0.noteheadARGB == expected && $0.displayedAccidental?.argb == expected &&
                                $0.augmentationDots.first?.argb == expected
                            })
                            #expect(layout.chords.allSatisfy { $0.stem.written?.argb == expected &&
                                $0.stem.written?.noteARGB == inherited })
                        }
                    }
                }
            }
            let (invalid, invalidPlan) = try snapshot(parent: "#invalid", component: nil)
            #expect(invalid == plain && invalidPlan.noteEvents == plan.noteEvents)
            let (hidden, hiddenPlan) = try snapshot(parent: "#FF0000", component: nil, hidden: true)
            let (hiddenPlain, _) = try snapshot(parent: nil, component: nil, hidden: true)
            #expect(hiddenPlan.noteEvents == plan.noteEvents)
            #expect(hidden != hiddenPlain)
            #expect(hidden.chords.isEmpty)
            if isRest {
                #expect(hidden.rests.allSatisfy { !$0.isBodyVisible && $0.argb == nil && $0.stemlets.isEmpty && $0.augmentationDots.first?.argb == 0xffff0000 })
            } else {
                #expect(hidden.items.allSatisfy { $0.noteheadInk == nil && $0.displayedAccidental == nil && $0.augmentationDots.first?.argb == 0xffff0000 })
            }
            let (suppressed, _) = try snapshot(parent: "#FF0000", component: nil, hidden: true, printDots: false)
            let (suppressedPlain, _) = try snapshot(parent: nil, component: nil, hidden: true, printDots: false)
            #expect(suppressed == suppressedPlain)
        }
    }
}

@Test
func noteColorKeepsSharedShaftAndBeamOwnershipIndependent() throws {
    let parser = MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter)
    let service = GrandStaffNotationLayoutService()
    for staff in [1, 2] {
        for hidden in [false, true] {
            let octave = staff == 1 ? 5 : 3
            let visibility = hidden ? " print-object=\"no\" print-spacing=\"no\"" : ""
            func snapshot(styled: Bool) throws -> (GrandStaffNotationLayout, GrandStaffNotationLayout, ScorePerformancePlan) {
                let a = styled ? " color=\"#FF0000\"" : ""
                let b = styled ? " color=\"#0000FF\"" : ""
                let invalid = styled ? " color=\"#invalid\"" : ""
                let shaft = styled ? " color=\"#00FF00\"" : ""
                let beam = styled ? " color=\"#112233\"" : ""
                let xml = """
                <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                <part id="P1"><measure number="1" implicit="yes"><attributes><divisions>8</divisions><time><beats>2</beats><beat-type>8</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
                <note\(a)\(visibility)><pitch><step>C</step><octave>\(octave)</octave></pitch><duration>4</duration><voice>1</voice><type>eighth</type><stem\(invalid)>up</stem><staff>\(staff)</staff><beam number="1"\(beam)>begin</beam></note>
                <note\(b)><chord/><pitch><step>G</step><octave>\(octave)</octave></pitch><duration>4</duration><voice>1</voice><type>eighth</type><stem\(shaft)>up</stem><staff>\(staff)</staff><beam number="1">begin</beam></note>
                <note\(a)><pitch><step>D</step><octave>\(octave)</octave></pitch><duration>4</duration><voice>1</voice><type>eighth</type><staff>\(staff)</staff><beam number="1">end</beam></note>
                </measure></part></score-partwise>
                """
                let score = try parser.parse(data: Data(xml.utf8))
                let plan = makeTestScorePerformancePlan(from: score)
                let projection = try ScoreNotationProjection(sourceScore: score)
                    .associatingPerformance(plan: plan, sourceScore: score, performedScore: score)
                let layout = service.makeLayout(projection: projection, measureSpans: score.measures.map(MusicXMLCoreMapping.measure),
                    viewportWidthStaffSpaces: 240, scrollTick: 0)
                let staticLayout = service.makeLayout(projection: ScoreNotationProjection(sourceNotes: projection.sourceNotes),
                    measureSpans: score.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 240, scrollTick: 0)
                return (layout, staticLayout, plan)
            }
            let (plain, _, plan) = try snapshot(styled: false)
            let (styled, staticLayout, styledPlan) = try snapshot(styled: true)
            #expect(plan.noteEvents == styledPlan.noteEvents)
            #expect(styled.items.map(\.xPosition) == plain.items.map(\.xPosition))
            #expect(styled.chords.map(\.xPosition) == plain.chords.map(\.xPosition))
            for layout in [styled, staticLayout] {
                #expect(layout.items.count == (hidden ? 2 : 3))
                #expect(layout.chords.count == 2)
                #expect(layout.beams.count == 1)
                let first = try #require(layout.chords.first)
                #expect(first.stem.written?.argb == 0xff00ff00)
                #expect(first.stem.written?.noteARGB == 0xff0000ff)
                #expect(layout.chords.last?.stem.written?.argb == 0xffff0000)
                #expect(layout.beams.first?.segments.first?.argb == 0xff112233)
            }
        }
    }
}
