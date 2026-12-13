import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import SwiftUI
import Testing

@MainActor
@Test
func writtenBarlineSymbolsRetainTheirOwnBoundaryAndInk() throws {
    try PianoNotationFont.register()
    let q = ScoreTimebase.ticksPerQuarter
    let attributes = "<attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves><clef number=\"1\"><sign>G</sign><line>2</line></clef><clef number=\"2\"><sign>F</sign><line>4</line></clef></attributes>"
    let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff></note>"
    func score(_ signs: Bool) throws -> MusicXMLScore {
        let left = signs ? "<segno smufl=\"segnoSerpent1\" color=\"#FF0000\" default-x=\"15\" default-y=\"30\"/>" : ""
        let middle = signs ? "<coda smufl=\"codaSquare\" color=\"#0000FF\" default-x=\"-10\" default-y=\"35\"/>" : ""
        let right = signs ? "<fermata type=\"upright\" color=\"#FF0000\">square</fermata><fermata type=\"inverted\" color=\"#0000FF\">angled</fermata>" : ""
        let measures = (1...12).map { n in
            "<measure number=\"\(n)\">\(n == 1 ? attributes : "")\(n == 3 ? "<barline location=\"left\">\(left)<repeat direction=\"forward\"/></barline>" : "")\(note)\(note)\(n == 6 ? "<barline location=\"middle\"><bar-style>dotted</bar-style>\(middle)</barline>" : "")\(note)\(note)\(n == 10 ? "<barline location=\"right\">\(right)<repeat direction=\"backward\"/></barline>" : "")</measure>"
        }.joined()
        return try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(("<score-partwise version=\"4.0\"><part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list><part id=\"P1\">" + measures + "</part></score-partwise>").utf8))
    }
    let written = try score(true)
    let plain = try score(false)
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: written)
    let baseline = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: plain)
    #expect(written.notes == plain.notes)
    #expect(written.repeatDirectives == plain.repeatDirectives)
    #expect(expanded.notes == baseline.notes && expanded.measures == baseline.measures)
    let projection = try ScoreNotationProjection(sourceScore: written)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: expanded), sourceScore: written, performedScore: expanded)
    let reference = try ScoreNotationProjection(sourceScore: plain)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: baseline), sourceScore: plain, performedScore: baseline)
    let visible = projection.marks.filter { $0.kind == .symbol || $0.kind == .fermata }
    #expect(visible.count == 8)
    #expect(Set(visible.map(\.id)).count == visible.count)
    for mark in visible {
        let source = try #require(mark.writtenPoint)
        guard case let .barline(measure, ordinal) = source.owner else {
            Issue.record("Expected written barline identity")
            continue
        }
        let owner = try #require(expanded.writtenBarlines.first {
            MusicXMLCoreMapping.measureOccurrence($0.measureOccurrenceID) == measure && $0.sourceOrdinal == ordinal
        })
        #expect(owner.tick == mark.tick)
        #expect(source.horizontalOriginTick == owner.tick)
        let raw = try #require(owner.sourceElement)
        let child = raw.children[source.sourceElementOrdinal]
        let native = try #require(owner.content.elements.first { $0.sourceOrdinal == source.sourceElementOrdinal })
        let style: MusicXMLStyle
        switch native.content {
        case let .symbol(_, value): style = value
        case let .fermata(value): style = value.style
        default:
            Issue.record("Expected typed barline symbol or fermata")
            continue
        }
        #expect(style.sourceAttributes == MusicXMLOpaqueAttributes(child.attributes))
        #expect(source.style == MusicXMLCoreMapping.style(style))
        #expect(MusicXMLCoreMapping.barlineMarks(owner, displayStaff: mark.staff).contains(mark))
        #expect(mark.attachedNoteID == nil)
    }
    #expect(visible.filter { $0.text == "segnoSerpent1" }.map(\.tick) == [8*q, 40*q])
    #expect(visible.filter { $0.text == "codaSquare" }.map(\.tick) == [22*q, 54*q])
    #expect(visible.filter { $0.kind == .fermata }.map(\.tick) == [40*q, 40*q, 72*q, 72*q])
    let service = GrandStaffNotationLayoutService()
    let prepared = service.prepare(input: .init(projection: projection, measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure)))
    let control = service.prepare(input: .init(projection: reference, measureSpans: baseline.measures.map(MusicXMLCoreMapping.measure)))
    for width in [480, 800, 1600] {
        for tick in [8*q, 22*q, 40*q, 54*q, 72*q] {
            for theme in [ColorScheme.light, .dark] {
                func render(_ layout: GrandStaffNotationLayoutService.Prepared) throws -> NotationRasterInk {
                    let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
                        size: CGSize(width: width, height: 320), lineSpacing: 14, prepared: layout,
                        overlay: .empty, context: .init(keySignatures: [1: .init(fifths: 0), 2: .init(fifths: 0)], meters: [1: .init(beats: 4, beatType: 4), 2: .init(beats: 4, beatType: 4)]),
                        focusedHand: nil, scrollTick: Double(tick))
                    if layout.input.projection == projection {
                        let viewport = presentation.viewportLayout
                        let marks = presentation.notationLayout.marks.filter {
                            $0.tick == tick && $0.pointInk?.source.owner.isBarline == true
                        }
                        #expect(!marks.isEmpty)
                        let barline = try #require(presentation.notationLayout.barlines.first { $0.tick == tick })
                        for mark in marks {
                            let delta = (mark.xPosition - barline.xPosition) * viewport.horizontalStaffSpaceCapacity
                            #expect(abs(delta - (mark.writtenXOffset ?? 0)) < 1e-8)
                            let baselineY = mark.pointBaselineFromStaffBottom(metrics: .init())
                            let ink = try #require(mark.pointInk)
                            if let y = mark.writtenPosition?.defaultY {
                                #expect(abs(baselineY + 4 + y) < 1e-8)
                            } else if mark.placement == .above {
                                #expect(baselineY - ink.bounds.minY < -4)
                            } else {
                                #expect(baselineY - ink.bounds.maxY > 0)
                            }
                        }
                    }
                    return try notationRasterInk(presentation, colorScheme: theme)
                }
                let actual = try render(prepared), omitted = try render(control)
                #expect(actual.hash != omitted.hash)
                #expect(actual.red + actual.blue > 0)
                #expect(omitted.red == 0 && omitted.blue == 0)
                print("NOTATION_BARLINE_SYMBOL|\(width)|\(tick)|\(theme)|\(actual.red)|\(actual.blue)|\(actual.hash)")
            }
        }
    }
}
