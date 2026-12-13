import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func allCanonicalClusterNamesPreserveWrittenInk() throws {
    let names = [
        "noteheadClusterSquareWhite",
        "noteheadClusterSquareBlack",
        "noteheadClusterRoundWhite",
        "noteheadClusterRoundBlack",
        "noteheadClusterDoubleWhole2nd",
        "noteheadClusterWhole2nd",
        "noteheadClusterHalf2nd",
        "noteheadClusterQuarter2nd",
        "noteheadClusterDoubleWhole3rd",
        "noteheadClusterWhole3rd",
        "noteheadClusterHalf3rd",
        "noteheadClusterQuarter3rd",
        "noteheadClusterDoubleWholeTop",
        "noteheadClusterDoubleWholeMiddle",
        "noteheadClusterDoubleWholeBottom",
        "noteheadClusterWholeTop",
        "noteheadClusterWholeMiddle",
        "noteheadClusterWholeBottom",
        "noteheadClusterHalfTop",
        "noteheadClusterHalfMiddle",
        "noteheadClusterHalfBottom",
        "noteheadClusterQuarterTop",
        "noteheadClusterQuarterMiddle",
        "noteheadClusterQuarterBottom",
        "noteheadDiamondClusterWhite2nd",
        "noteheadDiamondClusterBlack2nd",
        "noteheadDiamondClusterWhite3rd",
        "noteheadDiamondClusterBlack3rd",
        "noteheadDiamondClusterWhiteTop",
        "noteheadDiamondClusterWhiteMiddle",
        "noteheadDiamondClusterWhiteBottom",
        "noteheadDiamondClusterBlackTop",
        "noteheadDiamondClusterBlackMiddle",
        "noteheadDiamondClusterBlackBottom",
        "noteheadRectangularClusterBlackTop",
        "noteheadRectangularClusterBlackMiddle",
        "noteheadRectangularClusterBlackBottom",
        "noteheadRectangularClusterWhiteTop",
        "noteheadRectangularClusterWhiteMiddle",
        "noteheadRectangularClusterWhiteBottom"
    ]
    let notes = names.map { name in
        """
        <note><pitch><step>C</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type><stem>none</stem><notehead smufl="\(name)">other</notehead></note>
        """
    }.joined()
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>\(notes)</measure></part></score-partwise>
    """
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let control = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.replacingOccurrences(of: "<notehead smufl=\"[^\"]*\">other</notehead>", with: "", options: .regularExpression).utf8))
    let plan = makeTestScorePerformancePlan(from: source)
    let controlPlan = makeTestScorePerformancePlan(from: control)
    #expect(plan.noteEvents == controlPlan.noteEvents)
    #expect(plan.controllerEvents == controlPlan.controllerEvents)
    #expect(plan.tempoEvents == controlPlan.tempoEvents)
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: plan, sourceScore: source, performedScore: source)
    #expect(source.notes.compactMap { $0.appearance.notehead.sourceAttributes.sourceValue(for: "smufl") } == names)
    #expect(projection.sourceNotes.map(\.appearance) == source.notes.map { MusicXMLCoreMapping.noteAppearance($0.appearance) })
    #expect(projection.sourceNotes.compactMap { $0.appearance.noteheadStyle.smuflName } == names)
    #expect(projection.fallbacks.isEmpty)
    let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection, measureSpans: source.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 1000)
    #expect(layout.items.count == names.count)
    for item in layout.items {
        #expect(item.noteheadBounds(metrics: .init()) != nil)
    }
}

@Test
func namedClusterGroupingRespectsExplicitFamiliesAndFixedIntervals() throws {
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><notehead smufl="noteheadClusterQuarterBottom">other</notehead></note>
    <note><chord/><pitch><step>F</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><notehead smufl="noteheadClusterQuarterTop">other</notehead></note>
    <note><chord/><pitch><step>G</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><notehead smufl="noteheadClusterQuarterBottom">other</notehead></note>
    <note><chord/><pitch><step>C</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type><notehead smufl="noteheadClusterQuarterTop">other</notehead></note>
    <note><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><notehead smufl="noteheadClusterQuarter2nd">other</notehead></note>
    <note><chord/><pitch><step>F</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><notehead smufl="noteheadClusterQuarter2nd">other</notehead></note>
    <note><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><notehead smufl="noteheadClusterQuarter2nd">other</notehead></note>
    <note><chord/><pitch><step>A</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><notehead smufl="noteheadClusterQuarter2nd">other</notehead></note>
    <note><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><notehead smufl="noteheadClusterSquareBlack">other</notehead></note>
    <note><chord/><pitch><step>G</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><notehead smufl="noteheadClusterRoundBlack">other</notehead></note>
    </measure></part></score-partwise>
    """
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: source), sourceScore: source, performedScore: source)
    let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection, measureSpans: source.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 1000)
    #expect(projection.fallbacks.isEmpty)
    #expect(layout.items.count == 10)
    let grouped = layout.items.compactMap { item in item.noteheadInk?.clusterSpan.map { (item, $0) } }
    let groups = Dictionary(grouping: grouped, by: { $0.1.ownerID })
    #expect(groups.values.map(\.count).sorted() == [1, 1, 2, 2, 2])
    let singles = layout.items.filter { $0.noteheadInk?.clusterSpan == nil }
    #expect(singles.count == 2)
    #expect(singles.allSatisfy { $0.noteheadGlyphToken == .noteheadClusterQuarter2nd })
}

@Test
func namedClusterComponentsShareOneMeasuredBodyAcrossRepeats() throws {
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
    <barline location="left"><repeat direction="forward"/></barline>
    <note><pitch><step>C</step><octave>5</octave></pitch><duration>2</duration><type>half</type><notehead smufl="noteheadClusterHalfBottom">other</notehead></note>
    <note><chord/><pitch><step>D</step><octave>5</octave></pitch><duration>2</duration><type>half</type><notehead smufl="noteheadClusterHalfMiddle">other</notehead></note>
    <note><chord/><pitch><step>G</step><octave>5</octave></pitch><duration>2</duration><type>half</type><notehead smufl="noteheadClusterHalfTop">other</notehead></note>
    <barline location="right"><repeat direction="backward"/></barline></measure></part></score-partwise>
    """
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
    let plan = makeTestScorePerformancePlan(from: expanded)
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: plan, sourceScore: source, performedScore: expanded)
    #expect(projection.fallbacks.isEmpty)
    let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection, measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 1000)
    #expect(layout.items.count == 6)
    let groups = Dictionary(grouping: layout.items.compactMap { item in
        item.noteheadInk?.clusterSpan.map { (item, $0) }
    }, by: { $0.1.ownerID })
    #expect(groups.count == 2)
    for group in groups.values {
        #expect(group.count == 3)
        let owner = try #require(group.first { $0.0.occurrenceID == $0.1.ownerID }?.0)
        let bounds = try #require(owner.noteheadBounds(metrics: .init()))
        #expect(bounds.height > 2)
        for (item, span) in group {
            #expect(span.maximumStaffStep - span.minimumStaffStep == 4)
            #expect(item.noteheadXOffset == owner.noteheadXOffset)
            let actual = try #require(item.noteheadBounds(metrics: .init()))
            #expect(abs(actual.minY + Double(item.staffStep) / 2 - bounds.minY - Double(owner.staffStep) / 2) < 0.000001)
            #expect(abs(actual.maxY + Double(item.staffStep) / 2 - bounds.maxY - Double(owner.staffStep) / 2) < 0.000001)
        }
    }
}
