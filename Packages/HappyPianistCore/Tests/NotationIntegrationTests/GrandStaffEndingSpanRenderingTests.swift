import CoreGraphics
import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import SwiftUI
import Testing

/// Exercise the actual source adapter and the independent notation renderer.
/// Scrolling into the middle of an ending must not require either endpoint
/// to remain in the viewport.
@MainActor
@Test
func writtenEndingSpanRemainsVisibleAcrossViewports() throws {
    try PianoNotationFont.register()
    let q = ScoreTimebase.ticksPerQuarter
    let attributes = "<attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves><clef number=\"1\"><sign>G</sign><line>2</line></clef><clef number=\"2\"><sign>F</sign><line>4</line></clef></attributes>"
    let notes = String(repeating: "<note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff></note>", count: 4)
    func score(startVisible: Bool, endVisible: Bool, endType: String) throws -> MusicXMLScore {
        let startPrintObject = startVisible ? "yes" : "no"
        let endPrintObject = endVisible ? "yes" : "no"
        let start = "<barline location=\"left\"><ending number=\"1,2\" type=\"start\" print-object=\"\(startPrintObject)\" color=\"#FF0000\" default-y=\"45\" text-x=\"3\" text-y=\"-2\" end-length=\"10\">Prima</ending></barline>"
        let end = "<barline location=\"right\"><ending number=\"1,2\" type=\"\(endType)\" print-object=\"\(endPrintObject)\" color=\"#0000FF\" end-length=\"15\"/></barline>"
        let measures = (1...20).map { n in
            "<measure number=\"\(n)\">\(n == 2 ? start : "")\(n == 1 ? attributes : "")\(notes)\(n == 19 ? end : "")</measure>"
        }.joined()
        let xml = "<score-partwise version=\"4.0\"><part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list><part id=\"P1\">\(measures)</part></score-partwise>"
        return try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    }
    for endType in ["stop", "discontinue"] {
        let visible = try score(startVisible: true, endVisible: true, endType: endType)
        for startVisible in [true, false] {
            for endVisible in [true, false] {
                let written = try score(startVisible: startVisible, endVisible: endVisible, endType: endType)
                #expect(visible.notes == written.notes)
                #expect(visible.measures == written.measures)
                let projection = try ScoreNotationProjection(sourceScore: written)
                    .associatingPerformance(plan: makeTestScorePerformancePlan(from: written), sourceScore: written, performedScore: written)
                let service = GrandStaffNotationLayoutService()
                let prepared = service.prepare(input: .init(projection: projection, measureSpans: written.measures.map(MusicXMLCoreMapping.measure)))
                for width in [480, 800, 1600] {
                    let size = CGSize(width: width, height: 320)
                    for tick in [4*q, 40*q, 76*q] {
                        let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
                            size: size, lineSpacing: 14, prepared: prepared, overlay: .empty,
                            context: .init(keySignatures: [1: .init(fifths: 0), 2: .init(fifths: 0)], meters: [1: .init(beats: 4, beatType: 4), 2: .init(beats: 4, beatType: 4)]),
                            focusedHand: nil, scrollTick: Double(tick))
                        for theme in [ColorScheme.light, .dark] {
                            let ink = try notationRasterInk(presentation, colorScheme: theme)
                            let detail = "\(endType)/\(width)/\(tick)/\(theme)/\(startVisible)/\(endVisible)"
                            #expect((ink.red > 0) == startVisible, "\(detail): unexpected body visibility")
                            #expect((ink.blue > 0) == (startVisible && endVisible && endType == "stop" && tick == 76*q),
                                    "\(detail): unexpected terminal jog")
                            print("NOTATION_ENDING_SPAN|\(detail)|red=\(ink.red)|blue=\(ink.blue)|\(ink.hash)")
                        }
                    }
                }
            }
        }
    }
}

