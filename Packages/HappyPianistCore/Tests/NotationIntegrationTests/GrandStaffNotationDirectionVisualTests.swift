import CoreGraphics
import MusicCore
import ScorePerformance
import PianoPerformance
import CryptoKit
import Foundation
import ImageIO
import MusicXML
import NotationRasterTestSupport
@testable import PianoNotation
@testable import ScorePreparation
import SwiftUI
import Testing

@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1"))
func notationLegalSostenutoFactsAreNotOmitted() throws {
    let directions = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(fileURL: testFixtureURL("NotationFidelity/ReferenceScores/direction-semantics.musicxml"))
    let sostenuto = directions.pedalEvents.filter { $0.controller == .sostenuto }
    #expect(sostenuto.map(\.kind) == [.start, .stop])
}
@MainActor
@Test
func notationWrittenDirectionsRenderMeasuredSourceInkNotPlaybackEvents() throws {
    func model(_ body: String, staff: Int) throws -> VisualNotationModel {
        try ruleVisualModel(xml: """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        <direction placement="\(staff == 1 ? "above" : "below")">\(body)<staff>\(staff)</staff><sound tempo="90" dynamics="60" damper-pedal="yes"/></direction>
        <note><pitch><step>C</step><octave>\(staff == 1 ? 4 : 3)</octave></pitch><duration>4</duration><type>quarter</type><staff>\(staff)</staff></note>
        <note><pitch><step>E</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>
        <note><pitch><step>G</step><octave>4</octave></pitch><duration>8</duration><type>half</type><staff>1</staff></note>
        </measure></part></score-partwise>
        """, tick: 0)
    }
    let tokens = "p pp ppp pppp ppppp pppppp f ff fff ffff fffff ffffff mp mf sf sfp sfpp fp rf rfz sfz sffz fz n pf sfzp".split(separator: " ").map(String.init)
    var dynamicHashes = Set<String>()
    for token in tokens {
        let value = try model("<direction-type><dynamics color=\"#FF0000\"><\(token)/></dynamics></direction-type>", staff: 1)
        let snapshot = try visualSnapshot(model: value, scrollTick: 0, fullCanvas: true, inspectColors: true)
        #expect((snapshot.chromaticInk?.red ?? 0) > 0, "\(token)")
        dynamicHashes.insert(snapshot.hash)
        print("NOTATION_DIRECTION_DYNAMIC|\(token)|\(snapshot.chromaticInk?.red ?? 0)|\(snapshot.hash)")
    }
    #expect(dynamicHashes.count == tokens.count)
    var beatHashes = Set<String>()
    for beat in ["maxima", "long", "breve", "whole", "half", "quarter", "eighth", "16th", "32nd", "64th", "128th", "256th", "512th", "1024th"] {
        let value = try model("<direction-type><metronome color=\"#FF0000\"><beat-unit>\(beat)</beat-unit><beat-unit-dot/><per-minute>60-72</per-minute></metronome></direction-type>", staff: 1)
        let snapshot = try visualSnapshot(model: value, scrollTick: 0, fullCanvas: true, inspectColors: true)
        #expect((snapshot.chromaticInk?.red ?? 0) > 0, "\(beat)")
        beatHashes.insert(snapshot.hash)
        print("NOTATION_DIRECTION_BEAT|\(beat)|\(snapshot.chromaticInk?.red ?? 0)|\(snapshot.hash)")
    }
    #expect(beatHashes.count == 14)
    let controls: [(String, String)] = [
        ("blank", "<direction-type><words/></direction-type>"),
        ("hidden", "<direction-type><metronome print-object=\"no\"><beat-unit>quarter</beat-unit><per-minute>90</per-minute></metronome></direction-type>"),
        ("dynamic", "<direction-type><dynamics color=\"#FF0000\"><sfz/><p/></dynamics></direction-type>"),
        ("text", "<direction-type><words color=\"#FF0000\">dolce</words></direction-type>"),
        ("text-large", "<direction-type><words color=\"#FF0000\" font-size=\"18\">dolce</words></direction-type>"),
        ("text-fixed", "<direction-type><words color=\"#FF0000\" default-x=\"24\" default-y=\"55\">dolce</words></direction-type>"),
        ("rehearsal", "<direction-type><rehearsal color=\"#FF0000\">A</rehearsal></direction-type>"),
        ("segno", "<direction-type><segno color=\"#FF0000\"/></direction-type>"),
        ("coda", "<direction-type><coda color=\"#FF0000\"/></direction-type>"),
        ("tempo", "<direction-type><metronome color=\"#FF0000\" parentheses=\"yes\"><beat-unit>eighth</beat-unit><beat-unit-dot/><per-minute>60-72</per-minute></metronome></direction-type>"),
        ("modulation", "<direction-type><metronome color=\"#FF0000\"><beat-unit>quarter</beat-unit><beat-unit>eighth</beat-unit><beat-unit-dot/></metronome></direction-type>"),
        ("pedal", "<direction-type><pedal type=\"start\" line=\"no\" sign=\"yes\" color=\"#FF0000\"/></direction-type>"),
        ("sostenuto", "<direction-type><pedal type=\"sostenuto\" line=\"no\" sign=\"yes\" color=\"#FF0000\"/></direction-type>")
    ]
    for width in [480, 800, 1600] {
        for staff in [1, 2] {
            for theme in [ColorScheme.light, .dark] {
                let viewport = CGSize(width: CGFloat(width), height: 320)
                var results: [String: VisualSnapshot] = [:]
                for (name, body) in controls {
                    let value = try model(body, staff: staff)
                    let presentation = GrandStaffNotationPresentationViewModel().makePresentation(size: viewport,
                        lineSpacing: 14, prepared: value.prepared, overlay: value.overlay, context: value.context, focusedHand: nil, scrollTick: 0)
                    let snapshot = try visualSnapshot(model: value, scrollTick: 0, preparedPresentation: presentation,
                        viewport: viewport, fullCanvas: true, inspectColors: true, colorScheme: theme)
                    if name == "blank" || name == "hidden" {
                        #expect(presentation.notationLayout.marks.isEmpty)
                        #expect(snapshot.chromaticInk?.red == 0)
                    } else {
                        let mark = try #require(presentation.notationLayout.marks.first)
                        let ink = try #require(mark.pointInk)
                        #expect(ink.bounds.width > 0 && ink.bounds.height > 0)
                        #expect(mark.staffNumber == staff)
                        #expect((snapshot.chromaticInk?.red ?? 0) > 0, "\(name) / \(staff) / \(width) / \(theme)")
                    }
                    results[name] = snapshot
                    print("NOTATION_DIRECTION_POINT|\(name)|\(width)|\(staff)|\(theme)|\(snapshot.chromaticInk?.red ?? 0)|\(snapshot.hash)")
                }
                #expect(results["hidden"]?.hash == results["blank"]?.hash)
                #expect(results["text-fixed"]?.hash != results["text"]?.hash)
                #expect((results["text-large"]?.chromaticInk?.red ?? 0) > (results["text"]?.chromaticInk?.red ?? 0))
                #expect(results["segno"]?.hash != results["coda"]?.hash)
                #expect(results["pedal"]?.hash != results["sostenuto"]?.hash)
            }
        }
    }
}

@MainActor
@Test
func notationWrittenDirectionSpansDrawActualLineInkAcrossViewports() throws {
    let q = ScoreTimebase.ticksPerQuarter
    struct Control {
        let name: String
        let first: String
        let middle: String
        let last: String
        let line: Bool
        let ink: Bool

        init(_ name: String, _ first: String, _ middle: String, _ last: String,
             line: Bool = true, ink: Bool = true) {
            self.name = name
            self.first = first
            self.middle = middle
            self.last = last
            self.line = line
            self.ink = ink
        }
    }
    let controls: [Control] = [
        .init("blank", "", "", "", line: false, ink: false),
        .init("pedal-none", "<pedal type=\"start\" line=\"no\" sign=\"no\" color=\"#FF0000\"/>", "",
            "<pedal type=\"stop\" line=\"no\" sign=\"no\"/>", line: false, ink: false),
        .init("pedal-sign", "<pedal type=\"start\" line=\"no\" sign=\"yes\" color=\"#FF0000\"/>", "",
            "<pedal type=\"stop\" line=\"no\" sign=\"yes\" color=\"#FF0000\"/>", line: false),
        .init("pedal-line", "<pedal type=\"start\" line=\"yes\" sign=\"no\" color=\"#FF0000\"/>", "",
            "<pedal type=\"stop\" line=\"yes\" sign=\"no\"/>"),
        .init("pedal-notch", "<pedal type=\"sostenuto\" number=\"2\" line=\"yes\" sign=\"no\" color=\"#FF0000\"/>",
            "<pedal type=\"change\" number=\"02\" line=\"yes\" sign=\"no\"/>",
            "<pedal type=\"stop\" number=\"2\" line=\"yes\" sign=\"no\"/>"),
        .init("pedal-both", "<pedal type=\"sostenuto\" line=\"yes\" sign=\"yes\" color=\"#FF0000\"/>", "",
            "<pedal type=\"stop\" line=\"yes\" sign=\"yes\" color=\"#FF0000\"/>"),
        .init("octave", "<octave-shift type=\"down\" size=\"8\" color=\"#FF0000\"/>",
            "<octave-shift type=\"continue\" size=\"8\"/>", "<octave-shift type=\"stop\" size=\"8\"/>"),
        .init("dashes", "<dashes type=\"start\" color=\"#FF0000\" dash-length=\"6\" space-length=\"3\"/>",
            "<dashes type=\"continue\"/>", "<dashes type=\"stop\"/>"),
        .init("bracket", "<bracket type=\"start\" line-end=\"both\" end-length=\"8\" line-type=\"solid\" color=\"#FF0000\"/>",
            "<bracket type=\"continue\" line-end=\"none\"/>", "<bracket type=\"stop\" line-end=\"arrow\" end-length=\"8\"/>")
    ]
    func model(_ control: Control, staff: Int) throws -> VisualNotationModel {
        let placement = control.name.hasPrefix("pedal") || control.name.hasPrefix("octave-up") ? "below" : "above"
        func direction(_ body: String) -> String {
            body.isEmpty ? "" : "<direction placement=\"\(placement)\"><direction-type>\(body)</direction-type><staff>\(staff)</staff></direction>"
        }
        return try ruleVisualModel(xml: """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        \(direction(control.first))
        <note><pitch><step>C</step><octave>\(staff == 1 ? 4 : 3)</octave></pitch><duration>4</duration><type>quarter</type><staff>\(staff)</staff></note>
        \(direction(control.middle))
        <note><pitch><step>E</step><octave>\(staff == 1 ? 4 : 3)</octave></pitch><duration>4</duration><type>quarter</type><staff>\(staff)</staff></note>
        <note><pitch><step>G</step><octave>\(staff == 1 ? 4 : 3)</octave></pitch><duration>4</duration><type>quarter</type><staff>\(staff)</staff></note>
        \(direction(control.last))
        <note><pitch><step>C</step><octave>\(staff == 1 ? 5 : 4)</octave></pitch><duration>4</duration><type>quarter</type><staff>\(staff)</staff></note>
        </measure></part></score-partwise>
        """, tick: q)
    }

    for width in [480, 800, 1600] {
        for staff in [1, 2] {
            for theme in [ColorScheme.light, .dark] {
                let viewport = CGSize(width: CGFloat(width), height: 320)
                var results: [String: VisualSnapshot] = [:]
                for control in controls {
                    let value = try model(control, staff: staff)
                    let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
                        size: viewport, lineSpacing: 14, prepared: value.prepared, overlay: value.overlay, context: value.context,
                        focusedHand: nil, scrollTick: Double(q))
                    let snapshot = try visualSnapshot(model: value, scrollTick: Double(q),
                        preparedPresentation: presentation, viewport: viewport,
                        fullCanvas: true, inspectColors: true, colorScheme: theme)
                    let lines = presentation.notationLayout.directionLines
                    #expect(lines.isEmpty == !control.line, "\(control.name) / \(staff) / \(width)")
                    #expect(((snapshot.chromaticInk?.red ?? 0) > 0) == control.ink,
                        "\(control.name) / \(staff) / \(width) / \(theme)")
                    if control.line {
                        #expect(lines.allSatisfy { $0.startEndpoint.displayStaff == staff })
                        #expect(lines.contains { $0.body != nil })
                    }
                    results[control.name] = snapshot
                    print("NOTATION_DIRECTION_LINE|\(control.name)|\(width)|\(staff)|\(theme)|\(snapshot.chromaticInk?.red ?? 0)|\(snapshot.hash)")
                }
                #expect(results["pedal-none"]?.hash == results["blank"]?.hash)
                #expect(results["pedal-line"]?.hash != results["pedal-sign"]?.hash)
                #expect(results["pedal-line"]?.hash != results["pedal-notch"]?.hash)
                #expect(results["pedal-both"]?.hash != results["pedal-sign"]?.hash)
                #expect(results["dashes"]?.hash != results["bracket"]?.hash)
            }
        }
    }

    var octaveHashes = Set<String>()
    for size in [8, 15, 22] {
        for type in ["up", "down"] {
            let control = Control("octave-\(type)-\(size)",
                "<octave-shift type=\"\(type)\" size=\"\(size)\" color=\"#FF0000\"/>", "",
                "<octave-shift type=\"stop\" size=\"\(size)\"/>")
            let value = try model(control, staff: 1)
            let viewport = CGSize(width: 1600, height: 320)
            let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
                size: viewport, lineSpacing: 14, prepared: value.prepared, overlay: value.overlay, context: value.context, focusedHand: nil, scrollTick: Double(q))
            let image = try visualSnapshot(model: value, scrollTick: Double(q), preparedPresentation: presentation,
                viewport: viewport, fullCanvas: true, inspectColors: true)
            #expect((image.chromaticInk?.red ?? 0) > 0)
            #expect(presentation.notationLayout.directionLines.count == 1)
            #expect(presentation.notationLayout.marks.filter { $0.pointInk != nil }.count == 1)
            octaveHashes.insert(image.hash)
            print("NOTATION_DIRECTION_OCTAVE|\(control.name)|\(image.chromaticInk?.red ?? 0)|\(image.hash)")
        }
    }
    #expect(octaveHashes.count == 6)

    // All four written line styles and all five bracket endings must reach
    // Canvas, rather than differing only in projection or layout metadata.
    var bracketHashes = Set<String>()
    for style in ["solid", "dashed", "dotted", "wavy"] {
        for cap in ["up", "down", "both", "arrow", "none"] {
            let control = Control("bracket-\(style)-\(cap)",
                "<bracket type=\"start\" line-end=\"\(cap)\" line-type=\"\(style)\" color=\"#FF0000\" dash-length=\"6\" space-length=\"3\" end-length=\"10\"/>",
                "<bracket type=\"continue\" line-end=\"none\" color=\"#0000FF\"/>",
                "<bracket type=\"stop\" line-end=\"\(cap)\" end-length=\"10\"/>")
            let value = try model(control, staff: 1)
            let viewport = CGSize(width: 1600, height: 320)
            let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
                size: viewport, lineSpacing: 14, prepared: value.prepared, overlay: value.overlay, context: value.context, focusedHand: nil, scrollTick: Double(q))
            let image = try visualSnapshot(model: value, scrollTick: Double(q), preparedPresentation: presentation,
                viewport: viewport, fullCanvas: true, inspectColors: true)
            #expect((image.chromaticInk?.red ?? 0) > 0)
            #expect((image.chromaticInk?.blue ?? 0) > 0)
            #expect(presentation.notationLayout.directionLines.count == 2)
            bracketHashes.insert(image.hash)
            print("NOTATION_DIRECTION_BRACKET|\(control.name)|\(image.chromaticInk?.red ?? 0)|\(image.chromaticInk?.blue ?? 0)|\(image.hash)")
        }
    }
    #expect(bracketHashes.count == 20)
}

@MainActor
@Test
func notationWrittenBarlineStylesDrawActualInkAcrossViewports() throws {
    let q = ScoreTimebase.ticksPerQuarter
    let styles = ["regular", "dotted", "dashed", "heavy", "light-light", "light-heavy",
                  "heavy-light", "heavy-heavy", "tick", "short", "none"]

    func model(style: String, location: String, color: String) throws -> (VisualNotationModel, Int) {
        let barline = "<barline location=\"\(location)\"><bar-style color=\"\(color)\">\(style)</bar-style></barline>"
        let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>8</duration><type>half</type><staff>1</staff></note>"
        let tick = location == "left" ? 4 * q : location == "middle" ? 6 * q : 8 * q
        let value = try ruleVisualModel(xml: """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1">
        <measure number="1"><attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>\(note)\(note)</measure>
        <measure number="2">\(location == "left" ? barline : "")\(note)\(location == "middle" ? barline : "")\(note)\(location == "right" ? barline : "")</measure>
        <measure number="3">\(note)\(note)</measure>
        </part></score-partwise>
        """, tick: tick)
        return (value, tick)
    }

    for location in ["left", "middle", "right"] {
        for width in [480, 800, 1600] {
            let viewport = CGSize(width: CGFloat(width), height: 320)
            for theme in [ColorScheme.light, .dark] {
                var hashes = Set<String>()
                for style in styles {
                    let (value, tick) = try model(style: style, location: location, color: "#FF0000")
                    let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
                        size: viewport, lineSpacing: 14, prepared: value.prepared, overlay: value.overlay, context: value.context,
                        focusedHand: nil, scrollTick: Double(tick))
                    let image = try visualSnapshot(model: value, scrollTick: Double(tick),
                        preparedPresentation: presentation, viewport: viewport,
                        fullCanvas: true, inspectColors: true, colorScheme: theme)
                    let red = image.chromaticInk?.red ?? 0
                    #expect((red > 0) == (style != "none"), "\(style)/\(location)/\(width)/\(theme)")
                    hashes.insert(image.hash)
                    print("NOTATION_BARLINE_STYLE|\(style)|\(location)|\(width)|\(theme)|\(red)|\(image.hash)")
                }
                #expect(hashes.count == styles.count, "\(location)/\(width)/\(theme)")
            }
        }
    }
}
