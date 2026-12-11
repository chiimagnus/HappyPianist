import Foundation
import MusicCore
import MusicXML
@testable import PianoNotation
@testable import Practice
import SwiftUI
import Testing

@MainActor
@Test
func repeatedMeasureRestoresInheritedAttributeInkWithoutChangingNoteIdentity() throws {
    try PianoNotationFont.register()
    let first = """
        <attributes><divisions>4</divisions><key><fifths>2</fifths></key>
        <key number="2"><fifths>-2</fifths></key><time><beats>1</beats><beat-type>4</beat-type></time>
        <staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef>
        <clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        """
    let changed = """
        <attributes><key><fifths>4</fifths></key><time><beats>2</beats><beat-type>8</beat-type></time>
        <clef number="1"><sign>F</sign><line>4</line></clef>
        <clef number="2"><sign>G</sign><line>2</line></clef></attributes>
        """
    let notes = """
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>
        <backup><duration>4</duration></backup>
        <note><pitch><step>C</step><octave>3</octave></pitch><duration>4</duration><type>quarter</type><staff>2</staff></note>
        """
    let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">
        <measure number="1">\(first)\(notes)</measure>
        <measure number="2"><barline location="left"><repeat direction="forward"/></barline>\(notes)</measure>
        <measure number="3">\(changed)\(notes)<barline><repeat direction="backward"/></barline></measure>
        <measure number="4">\(notes)</measure></part></score-partwise>
        """
    let source = try MusicXMLParser().parse(data: Data(xml.utf8))
    let result = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
    #expect(result.approximationReason == nil)
    let performed = result.score
    let destination = try #require(performed.measures.first { $0.sourceMeasureIndex == 2 && $0.occurrenceIndex > 1 })
    let tick = destination.startTick
    var omitted = performed
    omitted.keySignatureEvents.removeAll { $0.tick == tick }
    omitted.timeSignatureEvents.removeAll { $0.tick == tick }
    omitted.clefEvents.removeAll { $0.tick == tick }
    var expected = omitted
    expected.keySignatureEvents += source.keySignatureEvents.filter { $0.tick == 0 }.map {
        .init(tick: tick, fifths: $0.fifths, modeToken: $0.modeToken, scope: $0.scope)
    }
    expected.timeSignatureEvents += source.timeSignatureEvents.filter { $0.tick == 0 }.map {
        .init(tick: tick, meter: $0.meter, scope: $0.scope)
    }
    expected.clefEvents += source.clefEvents.filter { $0.tick == 0 }.map {
        .init(tick: tick, signToken: $0.signToken, line: $0.line, octaveChange: $0.octaveChange,
              numberToken: $0.numberToken, scope: $0.scope)
    }
    let plan = makeTestScorePerformancePlan(from: performed)
    let service = GrandStaffNotationLayoutService()
    func projection(_ score: MusicXMLScore) -> ScoreNotationProjection {
        .init(plan: plan, sourceScore: source, performedScore: score)
    }
    func timeline(_ score: MusicXMLScore) -> ScoreAttributeTimeline {
        .init(timeSignatureEvents: score.timeSignatureEvents,
              keySignatureEvents: score.keySignatureEvents, clefEvents: score.clefEvents)
    }
    let actualProjection = projection(performed)
    let omittedProjection = projection(omitted)
    let expectedProjection = projection(expected)
    #expect(actualProjection.sourceNotes == omittedProjection.sourceNotes)
    #expect(actualProjection.performedOccurrences == omittedProjection.performedOccurrences)
    #expect(actualProjection.attributeChanges == expectedProjection.attributeChanges)
    #expect(omittedProjection.attributeChanges.filter { $0.tick == tick }.isEmpty)
    let changes = actualProjection.attributeChanges.filter { $0.tick == tick }
    #expect(changes.count == 2)
    #expect(changes.map(\.staff) == [1, 2])
    #expect(changes.map(\.keySignatureFifths) == [2, -2])
    #expect(changes.map(\.previousKeySignatureFifths) == [4, 4])
    #expect(changes.map { $0.clef?.signToken } == ["G", "F"])
    #expect(changes.map(\.meterText) == ["1/4", "1/4"])

    let actualContext = GrandStaffNotationContext(attributeTimeline: timeline(performed), atTick: tick)
    let omittedContext = GrandStaffNotationContext(attributeTimeline: timeline(omitted), atTick: tick)
    #expect(actualContext.keySignatureFifths == 2)
    #expect(actualContext.meters[1]?.displayText == "1/4")
    #expect(actualContext.trebleClefGlyphToken == .gClef)
    #expect(actualContext.bassClefGlyphToken == .fClef)
    #expect(actualContext != omittedContext)
    let actual = service.prepare(input: .init(projection: actualProjection, measureSpans: performed.measures))
    let control = service.prepare(input: .init(projection: expectedProjection, measureSpans: performed.measures))
    let without = service.prepare(input: .init(projection: omittedProjection, measureSpans: performed.measures))
    for width in [480, 800, 1600] {
        for theme in [ColorScheme.light, .dark] {
            func render(_ prepared: GrandStaffNotationLayoutService.Prepared,
                        _ context: GrandStaffNotationContext) throws -> NotationRasterInk {
                let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
                    size: CGSize(width: width, height: 320), lineSpacing: 14,
                    prepared: prepared, overlay: .empty, context: context,
                    focusedHand: nil, scrollTick: Double(tick))
                return try notationRasterInk(presentation, colorScheme: theme)
            }
            let observed = try render(actual, actualContext)
            let explicit = try render(control, .init(attributeTimeline: timeline(expected), atTick: tick))
            let missing = try render(without, omittedContext)
            #expect(observed.hash == explicit.hash)
            #expect(observed.hash != missing.hash)
            print("NOTATION_ATTRIBUTE_TRAVERSAL|\(width)|\(theme)|\(observed.hash)|\(missing.hash)")
        }
    }
}
