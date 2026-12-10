import CoreGraphics
import MusicCore
@testable import PianoNotation
import Testing

struct GrandStaffTextNoteheadInkTests {
    private let metrics = GrandStaffEngravingMetrics()

    @Test
    func orderedTextAndAccidentalPathsFitTheMeasuredHead() throws {
        let runs: [ScoreNoteheadTextRun] = [
            .init(kind: .displayText, text: "C", attributes: ["font-weight": "bold"]),
            .init(kind: .accidentalText, text: "sharp", attributes: ["color": "#FF0000"]),
            .init(kind: .displayText, text: "4")
        ]
        for token: GrandStaffGlyphToken in [.noteheadBlack, .noteheadHalf, .noteheadDiamondBlack] {
            let ink = try #require(GrandStaffTextNoteheadInk.make(base: .glyph(token), source: runs,
                metrics: metrics, staffStep: 0, noteSize: .full))
            #expect(!ink.body.isEmpty)
            #expect(ink.runs.count == 3)
            #expect(ink.runs.map(\.argb) == [nil, 0xFFFF0000, nil])
            let a = ink.runs[0].path.cgPath.boundingBoxOfPath
            let b = ink.runs[1].path.cgPath.boundingBoxOfPath
            let c = ink.runs[2].path.cgPath.boundingBoxOfPath
            #expect(a.midX < b.midX && b.midX < c.midX)
            let body = ink.body.cgPath.boundingBoxOfPath
            #expect(ink.bounds.minX <= body.minX && ink.bounds.maxX >= body.maxX)
            for run in ink.runs {
                let bounds = run.path.cgPath.boundingBoxOfPath
                #expect(body.contains(bounds))
                #expect(bounds.width > 0 && bounds.height > 0)
            }
        }
    }

    @Test
    func nativeShapingRespectsTypographyAndExplicitWhitespace() {
        let plain = GrandStaffWrittenTextInk.measure("C4", attributes: [:])
        let tracked = GrandStaffWrittenTextInk.measure("C4", attributes: ["letter-spacing": "0.5"])
        let bold = GrandStaffWrittenTextInk.measure("C4", attributes: ["font-weight": "bold"])
        let larger = GrandStaffWrittenTextInk.measure("C4", attributes: ["font-size": "18"])
        #expect(!plain.path.isEmpty)
        #expect(tracked.advance > plain.advance)
        #expect(bold.path != plain.path)
        #expect(larger.path.boundingBoxOfPath.height > plain.path.boundingBoxOfPath.height)
        let collapsed = GrandStaffWrittenTextInk.measure("C  4", attributes: [:])
        let preserved = GrandStaffWrittenTextInk.measure("C  4", attributes: ["xml:space": "preserve"])
        #expect(preserved.advance > collapsed.advance)
        let malformed = GrandStaffWrittenTextInk.measure("C4", attributes: ["rotation": "nan", "letter-spacing": "inf"])
        #expect(malformed == plain)
    }

    @Test
    func emptyAndUnsupportedRunsDoNotReplaceTheHead() {
        #expect(GrandStaffTextNoteheadInk.make(base: .glyph(.noteheadBlack), source: [],
            metrics: metrics, staffStep: 0, noteSize: .full) == nil)
        #expect(GrandStaffTextNoteheadInk.make(base: .glyph(.noteheadBlack),
            source: [.init(kind: .accidentalText, text: "invalid")],
            metrics: metrics, staffStep: 0, noteSize: .full) == nil)
    }
}
