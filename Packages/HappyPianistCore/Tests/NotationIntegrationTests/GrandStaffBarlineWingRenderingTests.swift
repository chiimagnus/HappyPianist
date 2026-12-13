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
func writtenRepeatWingsDrawDistinctInkWithoutChangingTraversal() throws {
    try PianoNotationFont.register()
    let q = ScoreTimebase.ticksPerQuarter
    let styles = ["none", "straight", "curved", "double-straight", "double-curved"]
    let attributes = "<attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves><clef number=\"1\"><sign>G</sign><line>2</line></clef><clef number=\"2\"><sign>F</sign><line>4</line></clef></attributes>"
    let notes = String(repeating: "<note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff></note>", count: 4)
    func score(winged: String?) throws -> MusicXMLScore {
        let attribute = winged.map { " winged=\"\($0)\"" } ?? ""
        let forward = "<barline location=\"left\"><bar-style color=\"#FF0000\">heavy-light</bar-style><repeat direction=\"forward\"\(attribute)/></barline>"
        let backward = "<barline location=\"right\"><bar-style color=\"#FF0000\">light-heavy</bar-style><repeat direction=\"backward\" times=\"3\"\(attribute)/></barline>"
        let measures = (1...12).map { n in
            "<measure number=\"\(n)\">\(n == 3 ? forward : "")\(n == 1 ? attributes : "")\(notes)\(n == 10 ? backward : "")</measure>"
        }.joined()
        let xml = "<score-partwise version=\"4.0\"><part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list><part id=\"P1\">\(measures)</part></score-partwise>"
        return try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    }

    let baseline = try score(winged: nil)
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: baseline)
    let service = GrandStaffNotationLayoutService()
    var prepared: [String: GrandStaffNotationLayoutService.Prepared] = [:]
    for token in ["omitted"] + styles {
        let written = try score(winged: token == "omitted" ? nil : token)
        let performed = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: written)
        #expect(written.notes == baseline.notes)
        #expect(written.repeatDirectives == baseline.repeatDirectives)
        #expect(performed.notes == expanded.notes && performed.measures == expanded.measures)
        let projection = try ScoreNotationProjection(sourceScore: written)
            .associatingPerformance(plan: makeTestScorePerformancePlan(from: written), sourceScore: written, performedScore: written)
        prepared[token] = service.prepare(input: .init(projection: projection, measureSpans: written.measures.map(MusicXMLCoreMapping.measure)))
    }
    for width in [480, 800, 1600] {
        let size = CGSize(width: width, height: 320)
        for tick in [8*q, 40*q] {
            for theme in [ColorScheme.light, .dark] {
                var ink: [String: NotationRasterInk] = [:]
                for token in ["omitted"] + styles {
                    let layout = try #require(prepared[token])
                    let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
                        size: size, lineSpacing: 14, prepared: layout, overlay: .empty,
                        context: .init(keySignatures: [1: .init(fifths: 0), 2: .init(fifths: 0)], meters: [1: .init(beats: 4, beatType: 4), 2: .init(beats: 4, beatType: 4)]),
                        focusedHand: nil, scrollTick: Double(tick))
                    let result = try notationRasterInk(presentation, colorScheme: theme)
                    #expect(result.red > 0)
                    ink[token] = result
                    print("NOTATION_REPEAT_WING|\(token)|\(width)|\(tick)|\(theme)|\(result.red)|\(result.redCoverage)|\(result.hash)")
                }
                #expect(ink["omitted"]?.hash == ink["none"]?.hash)
                let plain = try #require(ink["none"]?.red)
                for wing in styles.dropFirst() {
                    #expect(try #require(ink[wing]?.red) > plain)
                }
                // Wider spacing changes a boundary's raster phase. Compare integrated
                // colored coverage rather than counting only pixels over a threshold.
                #expect(try #require(ink["double-straight"]?.redCoverage) > #require(ink["straight"]?.redCoverage))
                #expect(try #require(ink["double-curved"]?.redCoverage) > #require(ink["curved"]?.redCoverage))
                #expect(Set(styles.compactMap { ink[$0]?.hash }).count == styles.count,
                        "The written wing shapes must remain distinct in actual ink")
            }
        }
    }
}
