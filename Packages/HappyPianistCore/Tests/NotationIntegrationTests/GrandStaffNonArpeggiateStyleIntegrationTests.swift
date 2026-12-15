import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func nonArpeggiateStylePreservesWrittenColorEndpointsAndPerformance() throws {
    for crossStaff in [false, true] {
        let lowerStaff = crossStaff ? 2 : 1
        let lowerOctave = crossStaff ? 3 : 4
        func snapshot(top: String, bottom: String, topHidden: Bool = false, bottomHidden: Bool = false)
            throws -> (ScoreNotationProjection, ScorePerformancePlan, [GrandStaffNotationMark], MusicXMLScore) {
            let a = topHidden ? #" print-object="no""# : ""
            let b = bottomHidden ? #" print-object="no""# : ""
            let xml = """
            <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
            <part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
            <barline location="left"><repeat direction="forward"/></barline>
            <note><pitch><step>E</step><octave>5</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff><notations\(a)><non-arpeggiate type="top" number="1"\(top)/></notations></note>
            <backup><duration>1</duration></backup>
            <note><pitch><step>C</step><octave>\(lowerOctave)</octave></pitch><duration>1</duration><voice>2</voice><type>quarter</type><staff>\(lowerStaff)</staff><notations\(b)><non-arpeggiate type="bottom" number="1"\(bottom)/></notations></note>
            <barline location="right"><repeat direction="backward"/></barline></measure></part></score-partwise>
            """
            let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
            let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
            let plan = makeTestScorePerformancePlan(from: expanded)
            let projection = try ScoreNotationProjection(sourceScore: source)
                .associatingPerformance(plan: plan, sourceScore: source, performedScore: expanded)
            let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection,
                measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 2_000, scrollTick: 0)
            return (projection, plan, layout.marks.filter { $0.kind == .nonArpeggiate }, source)
        }
        let plain = try snapshot(top: "", bottom: "")
        #expect(plain.2.count == 2)
        let colored = try snapshot(top: ##" color="#FF0000""##, bottom: "")
        let bottomColored = try snapshot(top: "", bottom: ##" color="#FF0000""##)
        let positioned = try snapshot(top: #" relative-x="-15" relative-y="10""#, bottom: #" relative-y="-10""#)
        let absolute = try snapshot(top: #" default-x="-30" default-y="20""#, bottom: #" default-y="-20""#)
        for variant in [colored, bottomColored, positioned, absolute] {
            #expect(variant.1.noteEvents == plain.1.noteEvents)
            #expect(variant.2.map(\.id) == plain.2.map(\.id))
            #expect(variant.2 != plain.2)
        }
        for (original, variant) in zip(plain.2, positioned.2) {
            let a = try #require(original.nonArpeggiateInk)
            let b = try #require(variant.nonArpeggiateInk)
            #expect(b.upper.x == a.upper.x - 1.5)
            #expect(b.lower.x == a.lower.x - 1.5)
            #expect(abs(b.upper.yStaffSpaces - a.upper.yStaffSpaces - 1) < 1e-9)
            #expect(abs(b.lower.yStaffSpaces - a.lower.yStaffSpaces + 1) < 1e-9)
            let aa = try #require(a.geometry(staffBottom: { Double($0 - 1) * 8 }, collisionLevel: original.collisionLevel)).bounds
            let bb = try #require(b.geometry(staffBottom: { Double($0 - 1) * 8 }, collisionLevel: variant.collisionLevel)).bounds
            #expect(abs(bb.minX - aa.minX + 1.5) < 1e-9)
            #expect(abs(bb.minY - aa.minY + 1) < 1e-9)
            #expect(abs(bb.maxY - aa.maxY - 1) < 1e-9)
        }
        for mark in colored.2 + bottomColored.2 {
            #expect(mark.nonArpeggiateInk?.argb == 0xFFFF0000)
        }
        for mark in absolute.2 {
            let ink = try #require(mark.nonArpeggiateInk)
            #expect(ink.upper.isAbsoluteX && ink.lower.isAbsoluteX)
            #expect(ink.upper.yStaffSpaces == 6 && ink.lower.yStaffSpaces == 2)
            #expect(ink.upper.x == ink.lower.x)
            let displaced = try #require(ink.geometry(staffBottom: { Double($0 - 1) * 8 }, collisionLevel: 2))
            let original = try #require(ink.geometry(staffBottom: { Double($0 - 1) * 8 }, collisionLevel: 0))
            #expect(displaced.bounds == original.bounds)
        }
        let equivalent = try snapshot(top: #" default-x="-35" relative-x="5" default-y="10" relative-y="10""#,
            bottom: #" default-y="-10" relative-y="-10""#)
        #expect(absolute.2 == equivalent.2)
        let conflicting = try snapshot(top: ##" color="#FF0000" default-x="-20""##,
            bottom: ##" color="#0000FF" default-x="-40""##)
        for mark in conflicting.2 {
            let ink = try #require(mark.nonArpeggiateInk)
            #expect(ink.argb == 0xFFFF0000)
            #expect(ink.upper.isAbsoluteX && ink.lower.isAbsoluteX)
            #expect(ink.upper.x != ink.lower.x)
            #expect(try #require(ink.geometry(staffBottom: { Double($0 - 1) * 8 }, collisionLevel: mark.collisionLevel)).bounds.width > 2)
        }
        let identified = try snapshot(top: #" id="bracket-top""#, bottom: #" id="bracket-bottom""#)
        #expect(identified.2 == plain.2)
        let endpoints = identified.0.sourceNotes.flatMap(\.appearance.nonArpeggiates)
        let nativeEndpoints = identified.3.notes.flatMap(\.appearance.nonArpeggiates)
        #expect(Set(nativeEndpoints.compactMap { $0.sourceAttributes.sourceValue(for: "id") }) == ["bracket-top", "bracket-bottom"])
        #expect(endpoints == nativeEndpoints.map(MusicXMLCoreMapping.nonArpeggiate))
        for visibility in [(true, false), (false, true), (true, true)] {
            let hidden = try snapshot(top: "", bottom: "", topHidden: visibility.0, bottomHidden: visibility.1)
            #expect(hidden.2.isEmpty)
            #expect(hidden.1.noteEvents == plain.1.noteEvents)
        }
    }
}

@Test
func displacedNonArpeggiateBracketRetainsInkOutsideOwnerViewport() throws {
    for crossStaff in [false, true] {
        let lowerStaff = crossStaff ? 2 : 1
        let lowerOctave = crossStaff ? 3 : 4
        let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        <note><pitch><step>E</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff><notations><non-arpeggiate type="top" relative-x="300" default-y="160"/></notations></note>
        <backup><duration>1</duration></backup>
        <note><pitch><step>C</step><octave>\(lowerOctave)</octave></pitch><duration>1</duration><voice>2</voice><type>quarter</type><staff>\(lowerStaff)</staff><notations><non-arpeggiate type="bottom" default-y="-160"/></notations></note>
        <note><pitch><step>G</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff></note>
        </measure></part></score-partwise>
        """
        let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        let projection = try ScoreNotationProjection(sourceScore: score)
            .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)
        let prepared = GrandStaffNotationLayoutService().prepare(input: .init(projection: projection, measureSpans: score.measures.map(MusicXMLCoreMapping.measure)))
        let view = GrandStaffNotationPresentationViewModel()
        func snapshot(tick: Double) -> GrandStaffNotationPresentation {
            view.makePresentation(size: .init(width: 360, height: 320), lineSpacing: 22,
                prepared: prepared, overlay: .empty, context: nil, focusedHand: nil, scrollTick: tick)
        }
        let first = snapshot(tick: 0)
        let second = snapshot(tick: Double(ScoreTimebase.ticksPerQuarter))
        let mark = try #require(second.notationLayout.marks.first { $0.kind == .nonArpeggiate })
        let ink = try #require(mark.nonArpeggiateInk)
        let layout = second.viewportLayout
        #expect(mark.xPosition < -0.2)
        let origin = layout.xPosition(mark.xPosition, clamped: false)
        let distance = Double((layout.staffBottomLineY(2) - layout.staffBottomLineY(1)) / layout.lineSpacing)
        let bounds = try #require(ink.geometry(staffBottom: { Double($0 - 1) * distance }, collisionLevel: mark.collisionLevel)).bounds
        #expect(origin + bounds.maxX * layout.lineSpacing > layout.contentMinX)
        #expect(origin + bounds.minX * layout.lineSpacing < layout.contentMaxX)
        let baseline = layout.staffBottomLineY(1) + layout.canvasYOffset
        #expect(baseline + bounds.minY * layout.lineSpacing >= 0)
        #expect(baseline + bounds.maxY * layout.lineSpacing <= layout.requiredHeight)
        #expect(first.viewportLayout.requiredHeight == layout.requiredHeight)
    }
}
