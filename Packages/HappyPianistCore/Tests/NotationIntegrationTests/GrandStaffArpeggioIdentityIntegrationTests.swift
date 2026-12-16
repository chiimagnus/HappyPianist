import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func arpeggiateGroupsFollowWrittenNumberAcrossVoicesStavesAndRepeats() throws {
    let service = GrandStaffNotationLayoutService()
    for crossStaff in [false, true] {
        for shared in [false, true] {
            func snapshot(hidden: Bool, style: String, lateDirection: String) throws -> (MusicXMLScore, ScoreNotationProjection, ScorePerformancePlan, GrandStaffNotationLayout) {
                let wrapper = hidden ? " print-object=\"no\"" : ""
                let lowerStaff = crossStaff ? 2 : 1
                let lowerOctave = crossStaff ? 3 : 4
                let lowerNumber = shared ? 1 : 2
                let xml = """
                <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                <part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
                <barline location="left"><repeat direction="forward"/></barline>
                <note><pitch><step>C</step><octave>5</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff><notations\(wrapper)><arpeggiate number="1" \(style)/></notations></note>
                <note><chord/><pitch><step>E</step><octave>5</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff><notations\(wrapper)><arpeggiate number="1" \(style)/></notations></note>
                <backup><duration>1</duration></backup>
                <note><pitch><step>C</step><octave>\(lowerOctave)</octave></pitch><duration>1</duration><voice>2</voice><type>quarter</type><staff>\(lowerStaff)</staff><notations\(wrapper)><arpeggiate number="\(lowerNumber)" \(style)/></notations></note>
                <note><chord/><pitch><step>G</step><octave>\(lowerOctave)</octave></pitch><duration>1</duration><voice>2</voice><type>quarter</type><staff>\(lowerStaff)</staff><notations\(wrapper)><arpeggiate number="\(lowerNumber)" direction="\(lateDirection)" \(style)/></notations></note>
                <barline location="right"><repeat direction="backward"/></barline></measure></part></score-partwise>
                """
                let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
                let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
                let plan = makeTestScorePerformancePlan(from: expanded)
                let projection = try ScoreNotationProjection(sourceScore: source)
                    .associatingPerformance(plan: plan, sourceScore: source, performedScore: expanded)
                return (source, projection, plan, service.makeLayout(projection: projection, measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure),
                    viewportWidthStaffSpaces: 2_000, scrollTick: 0))
            }
            func arpeggios(_ layout: GrandStaffNotationLayout) -> [GrandStaffNotationMark] {
                layout.marks.filter { if case .arpeggio = $0.kind { true } else { false } }
            }
            for direction in ["up", "down"] {
                let (_, source, plan, layout) = try snapshot(hidden: false, style: "", lateDirection: direction)
                let expectedToken: GrandStaffGlyphToken = direction == "up" ? .arpeggiatoUp : .arpeggiatoDown
                let marks = arpeggios(layout)
                #expect(marks.count == (shared ? 2 : 4))
                #expect(Set(marks.map(\.id)).count == marks.count)
                #expect(marks.filter { $0.kind == .arpeggio(expectedToken) }.count == 2)
                if shared && crossStaff {
                    #expect(marks.allSatisfy { $0.minimumStaffNumber == 2 && $0.maximumStaffNumber == 1 })
                }
                let (_, _, hiddenPlan, hiddenLayout) = try snapshot(hidden: true, style: "", lateDirection: direction)
                #expect(arpeggios(hiddenLayout).isEmpty)
                #expect(hiddenPlan.noteEvents == plan.noteEvents)
                let (styledNative, styledSource, styledPlan, styledLayout) = try snapshot(hidden: false,
                    style: "color=\"#8000FF00\" relative-x=\"-15\" relative-y=\"10\"",
                    lateDirection: direction)
                #expect(styledSource.sourceNotes != source.sourceNotes)
                #expect(styledPlan.noteEvents == plan.noteEvents)
                #expect(arpeggios(styledLayout).map(\.id) == marks.map(\.id))
                #expect(arpeggios(styledLayout) != marks)
                for (original, styled) in zip(marks, arpeggios(styledLayout)) {
                    let a = try #require(original.arpeggioInk)
                    let b = try #require(styled.arpeggioInk)
                    #expect(b.argb == 0x8000FF00)
                    #expect(b.relativeX == -1.5)
                    #expect(b.upper.staffNumber == a.upper.staffNumber)
                    #expect(b.lower.staffNumber == a.lower.staffNumber)
                    #expect(b.upper.yStaffSpaces == a.upper.yStaffSpaces + 1)
                    #expect(b.lower.yStaffSpaces == a.lower.yStaffSpaces + 1)
                    let g = try #require(a.geometry(staffBottom: { Double($0 - 1) * 8 }))
                    let h = try #require(b.geometry(staffBottom: { Double($0 - 1) * 8 }))
                    #expect(abs(h.bounds.minY - g.bounds.minY + 1) < 0.000001)
                    #expect(abs(h.bounds.height - g.bounds.height) < 0.000001)
                }
                for note in styledSource.sourceNotes {
                    let native = try #require(styledNative.notes.first { $0.sourceID.map(MusicXMLCoreMapping.noteID) == note.id })
                    #expect(note.arpeggiates == native.arpeggiates.map(MusicXMLCoreMapping.arpeggiate))
                    for (fact, written) in zip(note.arpeggiates, native.arpeggiates) {
                        #expect(fact.sourceID?.sourceNoteID == note.id)
                        #expect(written.sourceAttributes.sourceValue(for: "relative-x") == "-15")
                        #expect(written.sourceAttributes.sourceValue(for: "relative-y") == "10")
                        #expect(fact.isPrintObjectVisible)
                    }
                }
                if !shared {
                    for tick in Set(marks.map(\.tick)) {
                        let inks = marks.filter { $0.tick == tick }.compactMap(\.arpeggioInk)
                            .compactMap(\.horizontalBounds).sorted { $0.lowerBound < $1.lowerBound }
                        #expect(inks.count == 2)
                        if inks.count == 2 { #expect(inks[0].upperBound < inks[1].lowerBound) }
                    }
                }
            }
        }
    }
}


@Test
func arpeggiateMultipleDeclarationsPreserveIdentityAndDiagnoseOverlappingPerformanceGroups() throws {
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
    <barline location="left"><repeat direction="forward"/></barline>
    <note><pitch><step>C</step><octave>5</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff><notations><arpeggiate number="01" id="arp-first" unbroken="yes"/><arpeggiate number="2" id="arp-second" direction="down"/></notations></note>
    <note><chord/><pitch><step>E</step><octave>5</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff><notations><arpeggiate number="1"/><arpeggiate number="2"/></notations></note>
    <barline location="right"><repeat direction="backward"/></barline></measure></part></score-partwise>
    """
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
    let plan = makeTestScorePerformancePlan(from: expanded)
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: plan, sourceScore: source, performedScore: expanded)
    let notes = projection.sourceNotes
    #expect(notes.count == 2)
    let first = try #require(notes.first)
    #expect(first.arpeggiates.count == 2)
    #expect(first.arpeggiates.map(\.groupID) == ["1", "2"])
    let nativeFirst = try #require(source.notes.first)
    #expect(first.arpeggiates == nativeFirst.arpeggiates.map(MusicXMLCoreMapping.arpeggiate))
    #expect(nativeFirst.arpeggiates.first?.sourceAttributes.sourceValue(for: "number") == "01")
    #expect(nativeFirst.arpeggiates.first?.sourceAttributes.sourceValue(for: "id") == "arp-first")
    #expect(nativeFirst.arpeggiates.first?.sourceAttributes.sourceValue(for: "unbroken") == "yes")
    #expect(nativeFirst.arpeggiates.last?.sourceAttributes.sourceValue(for: "id") == "arp-second")
    let ids = notes.flatMap(\.arpeggiates).compactMap(\.sourceID)
    #expect(ids.count == 4)
    #expect(Set(ids).count == ids.count)
    let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection,
        measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 2_000, scrollTick: 0)
    let marks = layout.marks.filter { if case .arpeggio = $0.kind { true } else { false } }
    #expect(marks.count == 4)
    #expect(Set(marks.map(\.id)).count == 4)
    #expect(marks.filter { $0.kind == .arpeggio(.arpeggiatoDown) }.count == 2)
    #expect(marks.filter { $0.kind == .arpeggio(.arpeggiato) }.count == 2)
    let timing = try ScoreTimingScheduleBuilder().build(notes: expanded.notes, arpeggiateEnabled: true)
    #expect(timing.entries.count == 4)
    for entry in timing.entries {
        #expect(entry.provenance.contains(.approximation(reason: "arpeggio-multiple-groups-last-declaration")))
        #expect(entry.provenance.contains(.arpeggio(numberToken: "2", direction: .down))
                == (entry.onsetOffsetTicks > 0))
    }
    #expect(timing.entries.filter { $0.onsetOffsetTicks > 0 }.count == 2)
}
