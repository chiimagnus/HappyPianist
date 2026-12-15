import CoreGraphics
import Foundation
import MusicCore
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

/// MusicXML's trill-sound group describes playback, not the visible ornament.
/// Keep the authored values on their actual XML owners without making their
/// interpretation a prerequisite for faithful written notation.
@MainActor
@Test(arguments: ["trill-mark", "mordent", "inverted-mordent", "turn", "inverted-turn",
    "delayed-turn", "delayed-inverted-turn", "vertical-turn", "inverted-vertical-turn",
    "shake", "haydn", "wavy-line", "barline-wavy-line"], [false, true])
func trillSoundDeclarationsPreserveSourceAndWrittenInk(kind: String, timewise: Bool) async throws {
    let songID = UUID(uuidString: "1088B124-A106-4CBD-89C7-10C3D87BA9F3")!
    let variants: [[String: String]] = [
        ["start-note": "below", "trill-step": "half", "two-note-turn": "whole", "accelerate": "yes",
         "beats": "2.5", "second-beat": "12.5", "last-beat": "90"],
        ["start-note": "main", "trill-step": "unison", "two-note-turn": "half", "accelerate": "no",
         "beats": "5", "second-beat": "0", "last-beat": "100"],
        ["start-note": "upper", "trill-step": "whole", "two-note-turn": "none", "accelerate": "no",
         "beats": "4", "second-beat": "25", "last-beat": "75"]
    ]
    let attributes = "<attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves><clef number=\"1\"><sign>G</sign><line>2</line></clef><clef number=\"2\"><sign>F</sign><line>4</line></clef></attributes>"
    func note(_ step: String, _ ornament: String = "") -> String {
        "<note><pitch><step>\(step)</step><octave>4</octave></pitch><duration>2</duration><type>half</type><staff>1</staff>\(ornament.isEmpty ? "" : "<notations><ornaments>\(ornament)</ornaments></notations>")</note>"
    }
    func fixture(_ values: [String: String]?, name: String) throws -> Data {
        let extra = (values ?? [:]).sorted { $0.key < $1.key }.map { " \($0.key)=\"\($0.value)\"" }.joined()
        let isWave = kind.hasSuffix("wavy-line")
        let start = values == nil ? "" : isWave
            ? "<wavy-line type=\"start\" number=\"1\" color=\"#FF0000\"\(kind == "wavy-line" ? extra : "")/>"
            : "<\(kind) color=\"#FF0000\"\(extra)/>"
        let stop = values != nil && isWave ? "<wavy-line type=\"stop\" number=\"1\"/>" : ""
        let continuation = values != nil && kind == "barline-wavy-line"
            ? "<wavy-line type=\"continue\" number=\"1\" color=\"#FF0000\"\(extra)/>" : ""
        let bar = kind == "barline-wavy-line" ? "<barline location=\"right\"><bar-style>regular</bar-style>\(continuation)</barline>" : ""
        let measures = [attributes + note("C", start) + note("D") + bar, note("E") + note("F", stop)]
        let body = measures.enumerated().map { index, content in
            "<measure number=\"\(index + 1)\">\(timewise ? "<part id=\"P1\">\(content)</part>" : content)</measure>"
        }.joined()
        let root = timewise ? "score-timewise" : "score-partwise"
        let xml = "<\(root) version=\"4.0\"><part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>\(timewise ? body : "<part id=\"P1\">\(body)</part>")</\(root)>"
        let data = Data(xml.utf8)
        if let path = ProcessInfo.processInfo.environment["NOTATION_TRILL_SOUND_EVIDENCE"] {
            let directory = URL(fileURLWithPath: path)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: directory.appendingPathComponent("\(kind)-\(timewise ? "timewise" : "partwise")-\(name).musicxml"))
        }
        return data
    }
    func declaredValues(_ score: MusicXMLScore) throws -> [String: String] {
        if kind == "barline-wavy-line" {
            let bar = try #require(score.writtenBarlines.first { !$0.lineContinuations.isEmpty })
            let element = try #require(bar.sourceElement?.children.first { $0.name == "wavy-line" })
            let continuation = try #require(bar.lineContinuations.first)
            for (key, value) in element.attributes {
                #expect(continuation.content.style.style.sourceAttributes.sourceValue(for: key) == value)
            }
            return element.attributes
        }
        let mark = try #require(score.notes.first?.performanceNotations.first { $0.rawElementToken == kind })
        #expect(mark.sourceID != nil)
        return Dictionary(uniqueKeysWithValues: variants[0].keys.compactMap { key in
            mark.sourceAttributes.sourceValue(for: key).map { (key, $0) }
        })
    }
    func render(_ values: [String: String]?, name: String) async throws -> (NotationRasterInk, [Data]) {
        let data = try fixture(values, name: name)
        let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: data)
        let written = try await ScorePreparationService().prepareWritten(songID: songID, parsedScore: source)
        #expect(source.source?.originalData == data && written.sourceScore.source?.originalData == data)
        if let values {
            for score in [source, written.sourceScore] {
                let actual = try declaredValues(score)
                for key in variants[0].keys { #expect(actual[key] == values[key]) }
            }
        }
        let timeline = try #require(written.attributeTimeline)
        let prepared = GrandStaffNotationLayoutService().prepare(input: .init(
            projection: written.notationProjection, measureSpans: written.measureSpans))
        #expect(prepared.symbolFailures.isEmpty && prepared.imageFailures.isEmpty)
        let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
            size: .init(width: 1200, height: 800), lineSpacing: 16, prepared: prepared,
            overlay: .empty, context: .init(attributeTimeline: timeline, atTick: 0), focusedHand: nil, scrollTick: 0)
        let scroll = try notationRasterInk(presentation)
        let pages = try await GrandStaffScorePaperRenderer.openingPages(
            projection: written.notationProjection, measureSpans: written.measureSpans,
            attributeTimeline: timeline, title: "Trill sound declarations", composer: "", size: .init(width: 1000, height: 1200), maximumPages: 1)
        #expect(pages.count == 1)
        return (scroll, try pages.map { try #require($0.dataProvider?.data) as Data })
    }
    let absent = try await render(nil, name: "omitted")
    let plain = try await render([:], name: "ordinary")
    #expect(plain.0.red > 0 && absent.0.red == 0)
    #expect(plain.0.hash != absent.0.hash && plain.1 != absent.1)
    for (index, values) in variants.enumerated() {
        let authored = try await render(values, name: "authored-\(index)")
        #expect(authored.0.hash == plain.0.hash && authored.1 == plain.1)
    }
    print("TRILL_SOUND_SOURCE_INK|\(kind)|\(timewise)|\(plain.0.hash)|\(plain.0.red)|\(variants.count)")
}
