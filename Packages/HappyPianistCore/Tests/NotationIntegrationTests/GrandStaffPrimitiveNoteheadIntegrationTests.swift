import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func writtenRectanglesAndClustersAreNotUnsupportedGlyphs() throws {
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1">
      <attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
      <barline location="left"><repeat direction="forward"/></barline>
      <note><pitch><step>C</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type><stem>up</stem><notehead>rectangle</notehead></note>
      <note><pitch><step>D</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type><stem>up</stem><notehead>cluster</notehead></note>
      <note><chord/><pitch><step>F</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type><stem>up</stem><notehead>cluster</notehead></note>
      <note><chord/><pitch><step>G</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type><stem>up</stem><notehead>cluster</notehead></note>
      <barline location="right"><repeat direction="backward"/></barline>
    </measure></part></score-partwise>
    """
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let control = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.replacingOccurrences(of: "<notehead>rectangle</notehead>", with: "").replacingOccurrences(of: "<notehead>cluster</notehead>", with: "").utf8))
    let expander = MusicXMLStructureExpander()
    let expanded = expander.expandRepeatAndEndingIfPossible(score: source)
    let expandedControl = expander.expandRepeatAndEndingIfPossible(score: control)
    let plan = makeTestScorePerformancePlan(from: expanded)
    let controlPlan = makeTestScorePerformancePlan(from: expandedControl)
    #expect(plan.noteEvents == controlPlan.noteEvents)
    #expect(plan.tempoEvents == controlPlan.tempoEvents)
    #expect(plan.controllerEvents == controlPlan.controllerEvents)
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: plan, sourceScore: source, performedScore: expanded)
    #expect(projection.sourceNotes.map(\.noteheadToken) == ["rectangle", "cluster", "cluster", "cluster"])
    #expect(projection.fallbacks.isEmpty)
    let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection, measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 1000)
    #expect(layout.items.count == 8)
    #expect(layout.chords.count == 4)
    #expect(layout.chords.allSatisfy { $0.stem.isVisible })
    let metrics = GrandStaffEngravingMetrics()
    let rectangles = layout.items.filter { $0.noteheadInk == .rectangle(filled: true) }
    #expect(rectangles.count == 2)
    let clusters = layout.items.compactMap { item in
        item.noteheadInk?.clusterSpan.map { (item, $0) }
    }
    #expect(clusters.count == 6)
    let groups = Dictionary(grouping: clusters, by: { $0.1.ownerID })
    #expect(groups.count == 2)
    for (ownerID, group) in groups {
        #expect(group.count == 3)
        let owner = try #require(group.first { $0.0.occurrenceID == ownerID }?.0)
        let bounds = try #require(owner.noteheadBounds(metrics: metrics))
        #expect(bounds.height == 3.0)
        for (item, span) in group {
            #expect(span.minimumStaffStep == owner.staffStep)
            #expect(span.maximumStaffStep - span.minimumStaffStep == 3)
            #expect(item.noteheadXOffset == owner.noteheadXOffset)
            let memberBounds = try #require(item.noteheadBounds(metrics: metrics))
            #expect(memberBounds.minY + Double(item.staffStep) / 2 == bounds.minY + Double(owner.staffStep) / 2)
            #expect(memberBounds.maxY + Double(item.staffStep) / 2 == bounds.maxY + Double(owner.staffStep) / 2)
        }
    }
}

@Test
func clusterGroupingRespectsWrittenStaffChordAndAppearance() throws {
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1">
      <attributes><divisions>1</divisions><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
      <note><pitch><step>C</step><octave>5</octave></pitch><duration>2</duration><type>half</type><notehead>cluster</notehead><staff>1</staff></note>
      <note><chord/><pitch><step>D</step><octave>5</octave></pitch><duration>2</duration><type>half</type><notehead>cluster</notehead><staff>1</staff></note>
      <note><chord/><pitch><step>E</step><octave>5</octave></pitch><duration>2</duration><type>half</type><staff>1</staff></note>
      <note><chord/><pitch><step>F</step><octave>5</octave></pitch><duration>2</duration><type>half</type><notehead>cluster</notehead><staff>1</staff></note>
      <note><chord/><pitch><step>G</step><octave>5</octave></pitch><duration>2</duration><type>half</type><notehead color="#FF0000">cluster</notehead><staff>1</staff></note>
      <note><chord/><pitch><step>C</step><octave>3</octave></pitch><duration>2</duration><type>half</type><notehead>cluster</notehead><staff>2</staff></note>
      <note><pitch><step>C</step><octave>5</octave></pitch><duration>2</duration><type>half</type><notehead>cluster</notehead><staff>1</staff></note>
    </measure></part></score-partwise>
    """
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: source), sourceScore: source, performedScore: source)
    let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection, measureSpans: source.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 1000)
    #expect(projection.fallbacks.isEmpty)
    #expect(layout.items.count == 7)
    #expect(layout.items.filter { $0.noteheadGlyphToken == .noteheadHalf }.count == 1)
    let clusters = layout.items.compactMap { item in item.noteheadInk?.clusterSpan.map { (item, $0) } }
    let groups = Dictionary(grouping: clusters, by: { $0.1.ownerID })
    #expect(groups.values.map(\.count).sorted() == [1, 1, 1, 1, 2])
    for (item, span) in clusters {
        #expect(item.noteheadInk == .cluster(filled: false, span: span))
    }
    let metrics = GrandStaffEngravingMetrics()
    let uniqueHeads = layout.items.filter { item in
        item.noteheadInk?.clusterSpan.map { $0.ownerID == item.id } ?? true
    }
    for group in Dictionary(grouping: uniqueHeads, by: { "\($0.chordID ?? $0.id):\($0.staffNumber)" }).values {
        for (index, a) in group.enumerated() {
            let aBounds = try #require(a.noteheadBounds(metrics: metrics))
            let aScale = metrics.glyphScale(size: a.noteSize)
            let aX = a.noteheadXOffset * metrics.noteheadColumnWidth * aScale
            let aY = Double(a.staffStep) / 2
            for b in group.dropFirst(index + 1) {
                let bBounds = try #require(b.noteheadBounds(metrics: metrics))
                let bScale = metrics.glyphScale(size: b.noteSize)
                let bX = b.noteheadXOffset * metrics.noteheadColumnWidth * bScale
                let bY = Double(b.staffStep) / 2
                let overlapX = min(aX + aBounds.maxX * aScale, bX + bBounds.maxX * bScale)
                    - max(aX + aBounds.minX * aScale, bX + bBounds.minX * bScale)
                let overlapY = min(aY + aBounds.maxY * aScale, bY + bBounds.maxY * bScale)
                    - max(aY + aBounds.minY * aScale, bY + bBounds.minY * bScale)
                #expect(overlapX <= 0.000001 || overlapY <= 0.000001)
            }
        }
    }
}
