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
@Test
func notationExtendedHeadsAndCanonicalNamesRenderActualInk() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = notationTestTemporaryDirectory.appending(path: "PianoNotationExtendedHeads")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_EXTENDED_HEAD_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }

    func xml(type: String, duration: Int, declaration: String, stem: String = "") -> String {
        """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
        <note><pitch><step>C</step><octave>5</octave></pitch><duration>\(duration)</duration><type>\(type)</type>\(stem)\(declaration)</note>
        </measure></part></score-partwise>
        """
    }

    func control(type: ScoreNoteType, duration: Int, stem: String = "") throws
        -> (plan: ScorePerformancePlan, snapshots: [(width: Int, snapshot: VisualSnapshot)]) {
        let absentXML = xml(type: type.rawValue, duration: duration, declaration: "<notehead>none</notehead>", stem: stem)
        let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(absentXML.utf8))
        let plan = makeTestScorePerformancePlan(from: score)
        return (plan, try referenceSnapshots(ruleVisualModel(score: score, plan: plan, tick: 0)))
    }

    func check(name: String, type: ScoreNoteType, duration: Int, declaration: String,
               glyph: GrandStaffGlyphToken, stem: String = "", controlPlan: ScorePerformancePlan,
               controls: [(width: Int, snapshot: VisualSnapshot)]) throws {
        let sourceXML = xml(type: type.rawValue, duration: duration, declaration: declaration, stem: stem)
        let namedXML = xml(type: type.rawValue, duration: duration,
            declaration: "<notehead smufl=\"\(glyph.rawValue)\">other</notehead>", stem: stem)
        let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(sourceXML.utf8))
        let plan = makeTestScorePerformancePlan(from: source)
        #expect(plan.noteEvents == controlPlan.noteEvents && plan.controllerEvents == controlPlan.controllerEvents && plan.tempoEvents == controlPlan.tempoEvents)
        let model = try ruleVisualModel(score: source, plan: plan, tick: 0)
        let named = try ruleVisualModel(xml: namedXML, tick: 0)
        let layout = GrandStaffNotationLayoutService().makeLayout(prepared: model.prepared, context: model.context, viewportWidthStaffSpaces: 240)
        #expect(model.projection.fallbacks.isEmpty)
        #expect(layout.items.first?.noteheadGlyphToken == glyph)
        for (width, invisible) in controls {
            let viewport = CGSize(width: CGFloat(width), height: 320)
            let actual = try visualSnapshot(model: model, scrollTick: 0,
                imageURL: width == 800 ? output?.appending(path: name + ".png") : nil,
                viewport: viewport, fullCanvas: true)
            let canonical = try visualSnapshot(model: named, scrollTick: 0, viewport: viewport, fullCanvas: true)
            #expect(actual.hash == canonical.hash, Comment(rawValue: "\(name)/\(width): source and exact named glyph differ"))
            #expect(actual.sampledInkPixelCount > 100)
            #expect((actual.hash == invisible.hash) == (glyph == .noteheadNull), Comment(rawValue: "\(name)/\(width): missing or unexpected ink"))
            print("NOTATION_EXTENDED_HEAD_PROBE|\(name)|width=\(width)|source=\(actual.hash)|named=\(canonical.hash)|absent=\(invisible.hash)")
        }
    }

    let shapes = ["slash", "circle dot", "do", "re", "mi", "fa", "fa up", "so", "la", "ti"]
    let types: [(ScoreNoteType, Int)] = [(.quarter, 1), (.half, 2), (.whole, 4), (.breve, 8)]
    for (type, duration) in types {
        let reference = try control(type: type, duration: duration)
        for shape in shapes {
            for filled: Bool? in [nil, true, false] {
                let sourceShape = try #require(MusicXMLNoteheadShape(rawValue: shape))
                let glyph = try #require(type.noteheadInk(written: .shape(MusicXMLCoreMapping.noteheadShape(sourceShape)), filled: filled)?.glyphToken)
                let fillToken = filled.map { $0 ? "yes" : "no" }
                let attribute = fillToken.map { " filled=\"\($0)\"" } ?? ""
                try check(name: "\(shape.replacingOccurrences(of: " ", with: "-"))-\(type.rawValue)-\(fillToken ?? "default")",
                    type: type, duration: duration, declaration: "<notehead\(attribute)>\(shape)</notehead>", glyph: glyph, controlPlan: reference.plan, controls: reference.snapshots)
            }
        }
    }
    // Isolate actual named glyph ink from the separate stem-anchor/beam task.
    let namedReference = try control(type: .quarter, duration: 1, stem: "<stem>none</stem>")
    for name in ScoreNamedNoteheadGlyph.allCases {
        let glyph = try #require(GrandStaffGlyphToken(rawValue: name.rawValue))
        try check(name: name.rawValue, type: .quarter, duration: 1,
            declaration: "<notehead smufl=\"\(name.rawValue)\">other</notehead>", glyph: glyph, stem: "<stem>none</stem>",
            controlPlan: namedReference.plan, controls: namedReference.snapshots)
    }
}

@MainActor
@Test
func notationExplicitHeadAndAccidentalColorsPreserveInkAndPlaybackHighlight() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = notationTestTemporaryDirectory.appending(path: "PianoNotationWrittenColors")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_WRITTEN_COLOR_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }

    func model(head: String?, accidental: String?, staff: Int = 1, highlighted: Bool = false) throws -> VisualNotationModel {
        let headColor = head.map { " color=\"\($0)\"" } ?? ""
        let accidentalColor = accidental.map { " color=\"\($0)\"" } ?? ""
        let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions><staves>2</staves>
          <clef number="1"><sign>G</sign><line>2</line></clef>
          <clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        <note><pitch><step>C</step><alter>1</alter><octave>\(staff == 1 ? 5 : 3)</octave></pitch><duration>1</duration><type>quarter</type>
          <accidental\(accidentalColor) parentheses="yes">sharp</accidental>
          <stem>none</stem><notehead\(headColor) parentheses="yes">diamond</notehead><staff>\(staff)</staff></note>
        </measure></part></score-partwise>
        """
        let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        let hand: ScoreHand = staff == 1 ? .right : .left
        let assignments = Dictionary(uniqueKeysWithValues: try score.notes.map {
            (MusicXMLCoreMapping.noteID(try #require($0.sourceID)),
             ScoreHandAssignment(hand: hand, provenance: .user))
        })
        let plan = makeTestScorePerformancePlan(from: score, handAssignments: assignments)
        #expect(!plan.noteEvents.isEmpty && plan.noteEvents.allSatisfy { $0.handAssignment.hand == hand })
        let value = VisualNotationModel(
            measureSpans: score.measures.map(MusicXMLCoreMapping.measure),
            projection: try ScoreNotationProjection(sourceScore: score).associatingPerformance(
                plan: plan, sourceScore: score, performedScore: score),
            overlay: .empty,
            context: .init(attributeTimeline: try MusicXMLCoreMapping.attributeTimeline(score), atTick: 0))
        guard highlighted else { return value }
        return VisualNotationModel(prepared: value.prepared,
            overlay: .init(activeEventIDs: Set(value.projection.performedOccurrences.flatMap(\.performanceEventIDs)),
                activeTickRange: nil), context: value.context)
    }

    for width in [480, 800, 1600] {
        for theme: ColorScheme in [.light, .dark] {
            let viewport = CGSize(width: CGFloat(width), height: 320)
            func snapshot(_ model: VisualNotationModel, name: String? = nil) throws -> VisualSnapshot {
                let imageURL = width == 800 ? name.flatMap { output?.appending(path: "\(theme)-\($0).png") } : nil
                return try visualSnapshot(model: model, scrollTick: 0, imageURL: imageURL, viewport: viewport, fullCanvas: true,
                    inspectColors: true, colorScheme: theme)
            }
            let control = try snapshot(model(head: nil, accidental: nil), name: "control")
            let opaque = try snapshot(model(head: "#FF0000", accidental: "#0000FF"), name: "opaque")
            let explicitAlpha = try snapshot(model(head: "#FFFF0000", accidental: "#FF0000FF"))
            let partial = try snapshot(model(head: "#40FF0000", accidental: "#800000FF"), name: "partial")
            let transparent = try snapshot(model(head: "#00FF0000", accidental: "#000000FF"), name: "transparent")
            let transparentOther = try snapshot(model(head: "#0000FF00", accidental: "#00FF0000"))
            let headOnly = try snapshot(model(head: "#FF0000", accidental: nil))
            let accidentalOnly = try snapshot(model(head: nil, accidental: "#0000FF"))
            let invalid = try snapshot(model(head: "#abcdef", accidental: "#12345"))
            let ink = try #require(opaque.chromaticInk)
            let partialInk = try #require(partial.chromaticInk)
            #expect(opaque.hash != control.hash)
            #expect(explicitAlpha.hash == opaque.hash)
            #expect(ink.red > 0 && ink.blue > 0)
            #expect(headOnly.chromaticInk?.red == ink.red && headOnly.chromaticInk?.blue == 0)
            #expect(accidentalOnly.chromaticInk?.blue == ink.blue && accidentalOnly.chromaticInk?.red == 0)
            #expect(partialInk.red > 0 && partialInk.red < ink.red)
            #expect(partialInk.blue > 0 && partialInk.blue < ink.blue)
            #expect(transparent.chromaticInk?.red == 0 && transparent.chromaticInk?.blue == 0)
            #expect(transparent.hash == transparentOther.hash && transparent.hash != control.hash)
            #expect(invalid.hash == control.hash)

            // The playback overlay replaces RGB, not the source transparency.
            for staff in [1, 2] {
                let active = try snapshot(model(head: "#FF0000", accidental: "#0000FF", staff: staff, highlighted: true))
                let activeControl = try snapshot(model(head: nil, accidental: nil, staff: staff, highlighted: true))
                let activeTransparent = try snapshot(model(head: "#00FF0000", accidental: "#000000FF", staff: staff, highlighted: true))
                let activeInk = try #require(active.chromaticInk)
                #expect(active.hash == activeControl.hash)
                #expect(activeTransparent.hash != active.hash)
                #expect(staff == 1 ? activeInk.yellow > 0 : activeInk.cyan > 0)
                #expect(activeTransparent.chromaticInk?.yellow == 0 && activeTransparent.chromaticInk?.cyan == 0)
            }
            print("NOTATION_WRITTEN_COLOR_PROBE|width=\(width)|theme=\(theme)|opaque=\(opaque.hash)|transparent=\(transparent.hash)|red=\(ink.red)|blue=\(ink.blue)|partialRed=\(partialInk.red)|partialBlue=\(partialInk.blue)")
        }
    }
}

@MainActor
@Test
func notationNoteheadTextRendersNativeLetterAndAccidentalInk() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = notationTestTemporaryDirectory.appending(path: "PianoNotationTextHeads")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_TEXT_HEAD_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }

    func model(_ label: String, type: String, color: String = "#FF0000", active: Bool = false) throws -> VisualNotationModel {
        let xml = """
            <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
            <part id="P1"><measure number="1"><attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
            <note><pitch><step>G</step><octave>4</octave></pitch><duration>\(type == "half" ? 2 : 1)</duration>
            <type>\(type)</type><stem>none</stem><notehead color="\(color)">normal</notehead>\(label)</note></measure></part></score-partwise>
            """
        let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        let hand: ScoreHand = .right
        let assignments = Dictionary(uniqueKeysWithValues: try score.notes.map {
            (MusicXMLCoreMapping.noteID(try #require($0.sourceID)),
             ScoreHandAssignment(hand: hand, provenance: .user))
        })
        let plan = makeTestScorePerformancePlan(from: score, handAssignments: assignments)
        #expect(!plan.noteEvents.isEmpty && plan.noteEvents.allSatisfy { $0.handAssignment.hand == hand })
        let value = VisualNotationModel(
            measureSpans: score.measures.map(MusicXMLCoreMapping.measure),
            projection: try ScoreNotationProjection(sourceScore: score).associatingPerformance(
                plan: plan, sourceScore: score, performedScore: score),
            overlay: .empty,
            context: .init(attributeTimeline: try MusicXMLCoreMapping.attributeTimeline(score), atTick: 0))
        #expect(value.projection.fallbacks.isEmpty)
        guard active else { return value }
        let events = try #require(value.projection.performedOccurrences.first).performanceEventIDs
        return VisualNotationModel(prepared: value.prepared,
            overlay: .init(activeEventIDs: Set(events), activeTickRange: nil), context: value.context)
    }

    let label = """
    <notehead-text><display-text font-weight="bold">C</display-text><accidental-text>sharp</accidental-text><display-text>4</display-text></notehead-text>
    """
    let colored = label.replacingOccurrences(of: "<accidental-text>", with: "<accidental-text color=\"#0000FF\">")
    let alternative = label.replacingOccurrences(of: ">C<", with: ">G<")
    for width in [480, 800, 1600] {
        for theme: ColorScheme in [.light, .dark] {
            for type in ["quarter", "half"] {
                func snapshot(_ text: String, color: String = "#FF0000", active: Bool = false, name: String? = nil) throws -> VisualSnapshot {
                    let imageURL = width == 800 ? name.flatMap { output?.appending(path: "\(theme)-\(type)-\($0).png") } : nil
                    return try visualSnapshot(model: model(text, type: type, color: color, active: active),
                        scrollTick: 0, imageURL: imageURL, viewport: CGSize(width: CGFloat(width), height: 320),
                        fullCanvas: true, inspectColors: true, colorScheme: theme)
                }
                let plain = try snapshot("", name: "plain")
                let text = try snapshot(label, name: "text")
                let changed = try snapshot(alternative)
                let blue = try snapshot(colored, name: "colored")
                let half = try snapshot(label, color: "#80FF0000")
                let clear = try snapshot(label, color: "#00FF0000")
                let highlighted = try snapshot(label, active: true, name: "highlighted")
                let red = try #require(text.chromaticInk?.red)
                let halfRed = try #require(half.chromaticInk?.red)
                #expect(text.hash != plain.hash && text.hash != changed.hash && red > 0)
                #expect(blue.hash != text.hash && (blue.chromaticInk?.blue ?? 0) > 0)
                #expect(Double(halfRed) > Double(red) * 0.4 && Double(halfRed) < Double(red) * 0.6)
                #expect(clear.chromaticInk?.red == 0)
                #expect(highlighted.hash != text.hash && (highlighted.chromaticInk?.yellow ?? 0) > 0)
                print("NOTATION_TEXT_HEAD|\(type)|\(theme)|\(width)|\(plain.hash)|\(text.hash)|\(blue.hash)|\(highlighted.hash)")
            }
        }
    }
}

@MainActor
@Test
func notationNamedAccidentalTextUsesEveryCanonicalGlyph() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = notationTestTemporaryDirectory.appending(path: "PianoNotationNamedAccidentalText")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_NAMED_ACCIDENTAL_TEXT_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }
    try PianoNotationFont.register()
    let samples: Set<String> = ["accidentalSharp", "accidentalSharpOneArrowUp", "accSagittal5CommaUp",
        "medRenFlatHardB", "medRenNatural", "medRenSharpCroix", "kievanAccidentalFlat"]
    func model(_ run: String) throws -> VisualNotationModel {
        try ruleVisualModel(xml: """
            <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
            <part id="P1"><measure number="1"><attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
            <note><pitch><step>G</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type>
            <stem>none</stem><notehead color="#FF0000">normal</notehead><notehead-text><display-text>C</display-text>\(run)</notehead-text></note></measure></part></score-partwise>
            """, tick: 0)
    }
    func snapshot(_ model: VisualNotationModel, width: Int, theme: ColorScheme, imageURL: URL? = nil) throws -> VisualSnapshot {
        let viewport = CGSize(width: CGFloat(width), height: 320)
        let presentation = GrandStaffNotationPresentationViewModel().makePresentation(size: viewport, lineSpacing: 22,
            prepared: model.prepared, overlay: model.overlay,
            context: model.context, focusedHand: nil, scrollTick: 0)
        return try visualSnapshot(model: model, scrollTick: 0, preparedPresentation: presentation, imageURL: imageURL,
            viewport: viewport, fullCanvas: true, inspectColors: true, colorScheme: theme)
    }
    let names = ScoreNamedAccidentalGlyph.allCases
    #expect(names.count == 491)
    for glyph in names {
        let scalar = try #require(UnicodeScalar(glyph.codePoint))
        let named = try model("<accidental-text color=\"#0000FF\" smufl=\"\(glyph.name)\">other</accidental-text>")
        let direct = try model("<display-text color=\"#0000FF\" font-family=\"Bravura\">\(String(scalar))</display-text>")
        #expect(named.projection.fallbacks.isEmpty, "\(glyph.name)")
        #expect(named.projection.sourceNotes.first?.appearance.noteheadTextRuns.last?.writtenAccidental == .named(glyph))
        let configurations: [(Int, ColorScheme)] = samples.contains(glyph.name)
            ? [480, 800, 1600].flatMap { width in [ColorScheme.light, .dark].map { (width, $0) } }
            : [(800, .light)]
        for (width, theme) in configurations {
            let imageURL = samples.contains(glyph.name) && width == 800 ? output?.appending(path: "\(glyph.name)-\(theme).png") : nil
            let actual = try snapshot(named, width: width, theme: theme, imageURL: imageURL)
            let expected = try snapshot(direct, width: width, theme: theme)
            #expect(actual.hash == expected.hash, "\(glyph.name) / \(width) / \(theme)")
            let blueSignal = actual.chromaticInk?.blueOverGreen ?? 0
            #expect(blueSignal > 0, "\(glyph.name) / \(width) / \(theme)")
            if (actual.chromaticInk?.blue ?? 0) == 0 {
                // Preserve geometry and change only alpha to distinguish subpixel ink from omitted ink.
                let transparent = try model("<accidental-text color=\"#000000FF\" smufl=\"\(glyph.name)\">other</accidental-text>")
                let stem = "subpixel-\(glyph.name)-\(theme)-\(width)"
                let control = try snapshot(transparent, width: width, theme: theme,
                                           imageURL: output?.appending(path: "\(stem)-transparent.png"))
                #expect(control.chromaticInk?.blueOverGreen == 0, "\(stem)")
                #expect(actual.hash != control.hash, "\(stem): visible ink must differ from transparent control")
                if let output {
                    _ = try snapshot(named, width: width, theme: theme, imageURL: output.appending(path: "\(stem)-blue.png"))
                }
                print("NOTATION_NAMED_ACCIDENTAL_SUBPIXEL|\(stem)|\(blueSignal)|\(actual.hash)|\(control.hash)")
            }
            print("NOTATION_NAMED_ACCIDENTAL_TEXT|\(glyph.name)|\(glyph.codePoint)|\(theme)|\(width)|\(actual.hash)")
        }
    }
    let plain = try model("")
    for name in ["accSagittalUnused1", "accSagittalUnused2", "accSagittalUnused3", "accSagittalUnused4", "accidentalNotARealGlyph", "noteheadBlack"] {
        let unsupported = try model("<accidental-text smufl=\"\(name)\">sharp</accidental-text>")
        #expect(unsupported.projection.fallbacks.count == 1)
        #expect(unsupported.projection.fallbacks.first?.sourceKindToken == name)
        for width in [480, 800, 1600] {
            let actual = try snapshot(unsupported, width: width, theme: .light)
            let expected = try snapshot(plain, width: width, theme: .light)
            #expect(actual.hash == expected.hash, "\(name)")
        }
    }
}

@MainActor
@Test
func notationNamedAccidentalsUseSharedInkOutsideTheHead() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = notationTestTemporaryDirectory.appending(path: "PianoNotationNamedOutsideAccidentals")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_NAMED_OUTSIDE_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }
    try PianoNotationFont.register()
    let samples: Set<String> = ["accidentalSharp", "accidentalSharpOneArrowUp", "accSagittal5CommaUp",
        "medRenFlatHardB", "medRenNatural", "medRenSharpCroix", "kievanAccidentalFlat"]
    func model(name: String, value: String, ordinary: Bool = true, attached: Bool = true,
               standalone: Bool = true, enclosed: Bool = false, color: String = "#0000FF") throws -> VisualNotationModel {
        let attrs = "smufl=\"\(name)\""
        let accidental = ordinary ? "<accidental \(attrs) color=\"\(color)\" parentheses=\"\(enclosed ? "yes" : "no")\">\(value)</accidental>" : ""
        let upper = attached ? "<accidental-mark \(attrs) placement=\"above\" bracket=\"\(enclosed ? "yes" : "no")\">\(value)</accidental-mark>" : ""
        let lower = standalone ? "<accidental-mark \(attrs) placement=\"below\" size=\"cue\">\(value)</accidental-mark>" : ""
        return try ruleVisualModel(xml: """
            <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
            <part id="P1"><measure number="1"><attributes><divisions>1</divisions><key><fifths>1</fifths></key><clef><sign>G</sign><line>2</line></clef></attributes>
            <note><pitch><step>F</step><alter>1</alter><octave>5</octave></pitch><duration>1</duration><type>quarter</type><stem>none</stem>
            \(accidental)<notations><ornaments><turn placement="above"/>\(upper)</ornaments>\(lower)</notations></note>
            </measure></part></score-partwise>
            """, tick: 0)
    }
    func snapshot(_ model: VisualNotationModel, width: Int, theme: ColorScheme, imageURL: URL? = nil) throws -> VisualSnapshot {
        let viewport = CGSize(width: CGFloat(width), height: 320)
        let presentation = GrandStaffNotationPresentationViewModel().makePresentation(size: viewport, lineSpacing: 22,
            prepared: model.prepared, overlay: model.overlay,
            context: model.context, focusedHand: nil, scrollTick: 0)
        return try visualSnapshot(model: model, scrollTick: 0, preparedPresentation: presentation, imageURL: imageURL,
            viewport: viewport, fullCanvas: true, inspectColors: true, colorScheme: theme)
    }
    let service = GrandStaffNotationLayoutService()
    for glyph in ScoreNamedAccidentalGlyph.allCases {
        let name = glyph.name
        let source = try model(name: name, value: "other")
        let override = try model(name: name, value: "sharp")
        #expect(source.projection.fallbacks.isEmpty && override.projection.fallbacks.isEmpty, "\(name)")
        let layout = service.makeLayout(prepared: source.prepared,
            context: source.context, viewportWidthStaffSpaces: 240, scrollTick: 0)
        let ordinary = try #require(layout.items.first?.displayedAccidental?.ink)
        let ornament = try #require(layout.marks.compactMap(\.ornamentInk).first?.accidentals.first?.ink)
        let independent = try #require(layout.marks.compactMap { mark -> GrandStaffAccidentalMarkInk? in
            if case let .accidentalMark(ink) = mark.kind { return ink }; return nil
        }.first)
        let code = String(try #require(UnicodeScalar(glyph.codePoint)))
        #expect(ordinary.glyph == code && ornament.glyphInk.glyph == code && independent.glyphInk.glyph == code, "\(name)")
        #expect(ordinary.glyphName == name && ornament.glyphInk.glyphName == name && independent.glyphInk.glyphName == name)
        #expect(ordinary.bounds == ornament.glyphInk.bounds && ordinary.bounds == independent.glyphInk.bounds)
        let actual = try snapshot(source, width: 800, theme: .light)
        let equivalent = try snapshot(override, width: 800, theme: .light)
        #expect(actual.hash == equivalent.hash && (actual.chromaticInk?.blueOverGreen ?? 0) > 0, "\(name)")
        print("NOTATION_NAMED_OUTSIDE|\(name)|\(actual.hash)|\(equivalent.hash)")
        if samples.contains(name) {
            let enclosed = try model(name: name, value: "other", enclosed: true)
            let transparent = try model(name: name, value: "other", enclosed: true, color: "#000000FF")
            let noAttached = try model(name: name, value: "other", attached: false, enclosed: true)
            let noStandalone = try model(name: name, value: "other", standalone: false, enclosed: true)
            for width in [480, 800, 1600] {
                for theme in [ColorScheme.light, .dark] {
                    let visible = try snapshot(enclosed, width: width, theme: theme,
                        imageURL: width == 800 ? output?.appending(path: "\(name)-\(theme).png") : nil)
                    let zero = try snapshot(transparent, width: width, theme: theme)
                    let upper = try snapshot(noAttached, width: width, theme: theme)
                    let lower = try snapshot(noStandalone, width: width, theme: theme)
                    #expect(visible.hash != zero.hash && zero.chromaticInk?.blueOverGreen == 0, "\(name)")
                    #expect(visible.hash != upper.hash && visible.hash != lower.hash, "\(name)")
                    print("NOTATION_NAMED_OUTSIDE_CONTROL|\(name)|\(width)|\(theme)|\(visible.hash)|\(zero.hash)|\(upper.hash)|\(lower.hash)")
                }
            }
        }
    }
    let absent = try model(name: "", value: "other", ordinary: false, attached: false, standalone: false)
    for name in ["accSagittalUnused1", "accSagittalUnused2", "accSagittalUnused3", "accSagittalUnused4", "accidentalNotARealGlyph", "noteheadBlack"] {
        let invalid = try model(name: name, value: "sharp")
        #expect(invalid.projection.fallbacks.count == 3 && invalid.projection.fallbacks.allSatisfy { $0.sourceKindToken == name })
        for width in [480, 800, 1600] {
            let actual = try snapshot(invalid, width: width, theme: .light)
            let control = try snapshot(absent, width: width, theme: .light)
            #expect(actual.hash == control.hash, "\(name)")
        }
    }
}

@MainActor
@Test
func notationTextPositionsUseGlobalTenthsAndWrittenAnchors() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = notationTestTemporaryDirectory.appending(path: "PianoNotationTextPosition")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_TEXT_POSITION_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }
    let cases: [(String, String)] = [
        ("automatic", ""), ("relative", "relative-x=\"12.5\" relative-y=\"-7.5\""),
        ("absolute", "default-x=\"7.5\" relative-x=\"2.5\" default-y=\"-17.5\" relative-y=\"-2.5\" halign=\"right\" valign=\"top\""),
        ("absolute-sum", "default-x=\"10\" default-y=\"-20\" halign=\"right\" valign=\"top\""),
        ("left", "default-x=\"10\" default-y=\"-20\" halign=\"left\" valign=\"top\""),
        ("center", "default-x=\"10\" default-y=\"-20\" halign=\"center\" valign=\"top\""),
        ("justify-right", "default-x=\"10\" default-y=\"-20\" justify=\"right\" valign=\"top\""),
        ("bottom", "default-x=\"10\" default-y=\"-20\" halign=\"right\" valign=\"bottom\""),
        ("baseline", "default-x=\"10\" default-y=\"-20\" halign=\"right\" valign=\"baseline\""),
        ("above", "default-x=\"10\" default-y=\"40\" halign=\"right\" valign=\"top\"")
    ]
    let metrics = GrandStaffEngravingMetrics()
    for size in [ScoreNoteSize.full, .cue, .graceCue, .large] {
        let models = try cases.map { name, attributes in
            (name, try ruleVisualModel(xml: """
                <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                <part id="P1"><measure number="1"><attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
                <note><pitch><step>G</step><octave>4</octave></pitch><duration>1</duration><type size="\(size.rawValue)">quarter</type><stem>none</stem>
                <notehead color="#FF0000">normal</notehead><notehead-text><display-text color="#0000FF" \(attributes)>C4</display-text></notehead-text></note>
                </measure></part></score-partwise>
                """, tick: 0))
        }
        for width in [480, 800, 1600] {
            let viewport = CGSize(width: CGFloat(width), height: 320)
            for theme: ColorScheme in [.light, .dark] {
                var hashes: [String: String] = [:]
                for (name, model) in models {
                    #expect(model.projection.fallbacks.isEmpty)
                    let presentation = GrandStaffNotationPresentationViewModel().makePresentation(size: viewport, lineSpacing: 22,
                        prepared: model.prepared, overlay: model.overlay,
                        context: model.context, focusedHand: nil, scrollTick: 0)
                    let item = try #require(presentation.notationLayout.items.first)
                    guard case let .text(ink) = item.noteheadInk else { Issue.record("Missing positioned text"); continue }
                    let layout = presentation.viewportLayout
                    let scale = metrics.glyphScale(size: item.noteSize)
                    let unit = layout.lineSpacing * scale
                    let x = layout.xPosition(item.xPosition) + item.noteheadXOffset * layout.noteheadColumnWidth * scale
                    let y = layout.yPosition(staffStep: item.staffStep, staffNumber: item.staffNumber) + layout.canvasYOffset
                    let box = ink.runs[0].path.cgPath.boundingBoxOfPath
                    let bounds = CGRect(x: x + box.minX * unit, y: y - box.maxY * unit, width: box.width * unit, height: box.height * unit)
                    #expect(bounds.minY >= 0 && bounds.maxY <= layout.requiredHeight)
                    let imageURL = width == 800 && size == .full ? output?.appending(path: "\(name)-\(theme).png") : nil
                    let snapshot = try visualSnapshot(model: model, scrollTick: 0, preparedPresentation: presentation,
                        imageURL: imageURL, viewport: viewport, fullCanvas: true, inspectColors: true, colorScheme: theme)
                    #expect((snapshot.chromaticInk?.blueOverGreen ?? 0) > 0, "\(name) / \(size.rawValue) / \(width)")
                    hashes[name] = snapshot.hash
                    print("NOTATION_TEXT_POSITION|\(name)|\(size.rawValue)|\(width)|\(theme)|\(bounds.minX)|\(bounds.minY)|\(bounds.maxX)|\(bounds.maxY)|\(snapshot.hash)")
                }
                #expect(hashes["absolute"] == hashes["absolute-sum"] && hashes["absolute"] == hashes["justify-right"])
                #expect(Set(["automatic", "relative", "absolute", "left", "center", "bottom", "baseline", "above"].compactMap { hashes[$0] }).count == 8)
            }
        }
    }
}

@MainActor
@Test
func notationTextHeadTypographyUsesWrittenLinesAndEnclosures() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = notationTestTemporaryDirectory.appending(path: "PianoNotationTextTypography")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_TEXT_TYPOGRAPHY_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }

    let shapes = ["none", "rectangle", "square", "oval", "circle", "bracket", "inverted-bracket", "triangle",
        "diamond", "pentagon", "hexagon", "heptagon", "octagon", "nonagon", "decagon"]
    let groups: [[(String, String)]] = [
        shapes.map { ($0, "<display-text enclosure=\"\($0)\">C4</display-text>") },
        [("single", "<display-text>WW I</display-text>")] + ["left", "center", "right"].map {
            ("justify-\($0)", "<display-text justify=\"\($0)\">WW\nI</display-text>")
        },
        ["80", "180"].map { ("leading-\($0)", "<display-text line-height=\"\($0)\">WW\nI</display-text>") },
        ["left", "center", "right"].map {
            ("rotate-\($0)", "<display-text>F</display-text><display-text rotation=\"90\" halign=\"\($0)\" valign=\"baseline\">C4</display-text>")
        }
    ]
    for width in [480, 800, 1600] {
        for theme: ColorScheme in [.light, .dark] {
            let viewport = CGSize(width: CGFloat(width), height: 320)
            for group in groups {
                var hashes = Set<String>()
                for (name, runs) in group {
                    let model = try ruleVisualModel(xml: """
                        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                        <part id="P1"><measure number="1"><attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
                        <note><pitch><step>G</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type>
                        <stem>none</stem><notehead color="#FF0000">normal</notehead><notehead-text>\(runs)</notehead-text></note></measure></part></score-partwise>
                        """, tick: 0)
                    #expect(model.projection.fallbacks.isEmpty)
                    let presentation = GrandStaffNotationPresentationViewModel().makePresentation(size: viewport, lineSpacing: 22,
                        prepared: model.prepared, overlay: model.overlay,
                        context: model.context, focusedHand: nil, scrollTick: 0)
                    let imageURL = width == 800 && theme == .light ? output?.appending(path: "\(name).png") : nil
                    let snapshot = try visualSnapshot(model: model, scrollTick: 0, preparedPresentation: presentation,
                        imageURL: imageURL, viewport: viewport, fullCanvas: true, inspectColors: true, colorScheme: theme)
                    #expect((snapshot.chromaticInk?.red ?? 0) > 0, "\(name)")
                    #expect(hashes.insert(snapshot.hash).inserted, "\(name) / \(theme) / \(width)")
                    print("NOTATION_TEXT_TYPOGRAPHY|\(name)|\(theme)|\(width)|\(snapshot.hash)")
                }
            }
        }
    }
}

@MainActor
@Test
func notationNamedClustersRenderCanonicalInkAndCoherentAssemblies() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = notationTestTemporaryDirectory.appending(path: "PianoNotationNamedClusters")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_NAMED_CLUSTER_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }

    func model(_ notes: [(String, String?)], color: String = "#FF0000", active: Int? = nil) throws -> VisualNotationModel {
        let elements = notes.enumerated().map { index, note in
            let head = note.1.map { "<notehead color=\"\(color)\" smufl=\"\($0)\">other</notehead>" } ?? "<notehead>none</notehead>"
            return """
            <note>\(index == 0 ? "" : "<chord/>")<pitch><step>\(note.0)</step><octave>4</octave></pitch>
            <duration>2</duration><type>half</type><stem>none</stem>\(head)</note>
            """
        }.joined()
        let xml = """
            <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
            <part id="P1"><measure number="1"><attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
            \(elements)</measure></part></score-partwise>
            """
        let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        let hand: ScoreHand = .right
        let assignments = Dictionary(uniqueKeysWithValues: try score.notes.map {
            (MusicXMLCoreMapping.noteID(try #require($0.sourceID)),
             ScoreHandAssignment(hand: hand, provenance: .user))
        })
        let plan = makeTestScorePerformancePlan(from: score, handAssignments: assignments)
        #expect(!plan.noteEvents.isEmpty && plan.noteEvents.allSatisfy { $0.handAssignment.hand == hand })
        let value = VisualNotationModel(
            measureSpans: score.measures.map(MusicXMLCoreMapping.measure),
            projection: try ScoreNotationProjection(sourceScore: score).associatingPerformance(
                plan: plan, sourceScore: score, performedScore: score),
            overlay: .empty,
            context: .init(attributeTimeline: try MusicXMLCoreMapping.attributeTimeline(score), atTick: 0))
        #expect(value.projection.fallbacks.isEmpty)
        guard let active else { return value }
        let occurrence = value.projection.performedOccurrences[active]
        return VisualNotationModel(prepared: value.prepared,
            overlay: .init(activeEventIDs: Set(occurrence.performanceEventIDs), activeTickRange: nil), context: value.context)
    }

    for width in [480, 800, 1600] {
        let viewport = CGSize(width: CGFloat(width), height: 320)
        for theme: ColorScheme in [.light, .dark] {
            func snapshot(_ value: VisualNotationModel, name: String? = nil) throws -> VisualSnapshot {
                let imageURL = width == 800 ? name.flatMap { output?.appending(path: "\(theme)-\($0).png") } : nil
                return try visualSnapshot(model: value, scrollTick: 0, imageURL: imageURL, viewport: viewport,
                    fullCanvas: true, inspectColors: true, colorScheme: theme)
            }
            let absent = try snapshot(model([("G", nil)]))
            if theme == .light {
                for name in ScoreNamedClusterGlyph.allCases {
                    let actual = try snapshot(model([("G", name.rawValue)]), name: name.rawValue)
                    #expect(actual.hash != absent.hash && (actual.chromaticInk?.red ?? 0) > 0, Comment(rawValue: name.rawValue))
                    print("NOTATION_NAMED_CLUSTER_GLYPH|\(name.rawValue)|\(width)|\(actual.hash)")
                }
            }
            for bottom in ScoreNamedClusterGlyph.allCases where bottom.rawValue.hasSuffix("Bottom") {
                let family = String(bottom.rawValue.dropLast("Bottom".count))
                let notes: [(String, String?)] = [("E", bottom.rawValue), ("G", family + "Middle"), ("B", family + "Top")]
                let full = try snapshot(model(notes), name: family)
                let endpoints = try snapshot(model([notes[0], notes[2]]))
                let half = try snapshot(model(notes, color: "#80FF0000"), name: family + "-alpha")
                let transparent = try snapshot(model(notes, color: "#00FF0000"))
                let owner = try snapshot(model(notes, active: 0))
                let member = try snapshot(model(notes, active: 2), name: family + "-highlighted")
                let red = try #require(full.chromaticInk?.red)
                let halfRed = try #require(half.chromaticInk?.red)
                #expect(red > 0)
                #expect(full.hash == endpoints.hash, Comment(rawValue: family + ": explicit middle vs assembled span"))
                #expect(Double(halfRed) > Double(red) * 0.42 && Double(halfRed) < Double(red) * 0.58)
                #expect(transparent.chromaticInk?.red == 0)
                #expect(owner.hash == member.hash && owner.hash != full.hash)
                #expect((member.chromaticInk?.yellow ?? 0) > 0)
                print("NOTATION_NAMED_CLUSTER_ASSEMBLY|\(family)|\(width)|\(theme)|\(full.hash)|\(endpoints.hash)|red=\(red)|halfRed=\(halfRed)")
            }
            for name in ["noteheadClusterSquareWhite", "noteheadClusterSquareBlack", "noteheadClusterRoundWhite", "noteheadClusterRoundBlack"] {
                let short = try snapshot(model([("G", name)]))
                let long = try snapshot(model([("E", name), ("G", name), ("B", name)]), name: name + "-span")
                #expect((long.chromaticInk?.red ?? 0) > (short.chromaticInk?.red ?? 0))
                print("NOTATION_NAMED_CLUSTER_PRIMITIVE|\(name)|\(width)|\(theme)|\(short.hash)|\(long.hash)")
            }
        }
    }
}

@MainActor
@Test
func notationPrimitiveHeadsUseMeasuredNativeInkAndSharedClusterHighlight() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = notationTestTemporaryDirectory.appending(path: "PianoNotationPrimitiveHeads")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_PRIMITIVE_HEAD_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }

    func model(shape: String, pitches: [String], filled: Bool?, parentheses: Bool = false,
               type: String = "quarter", color: String = "#FF0000", active: Int? = nil) throws -> VisualNotationModel {
        let duration = type == "half" ? 2 : 1
        let fill = filled.map { " filled=\"\($0 ? "yes" : "no")\"" } ?? ""
        let parens = parentheses ? " parentheses=\"yes\"" : ""
        let notes = pitches.enumerated().map { index, step in
            """
            <note>\(index == 0 ? "" : "<chord/>")<pitch><step>\(step)</step><octave>4</octave></pitch>
            <duration>\(duration)</duration><type>\(type)</type><stem>none</stem>
            <notehead color="\(color)"\(fill)\(parens)>\(shape)</notehead></note>
            """
        }.joined()
        let xml = """
            <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
            <part id="P1"><measure number="1"><attributes><divisions>1</divisions>
            <clef><sign>G</sign><line>2</line></clef></attributes>\(notes)</measure></part></score-partwise>
            """
        let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        let hand: ScoreHand = .right
        let assignments = Dictionary(uniqueKeysWithValues: try score.notes.map {
            (MusicXMLCoreMapping.noteID(try #require($0.sourceID)),
             ScoreHandAssignment(hand: hand, provenance: .user))
        })
        let plan = makeTestScorePerformancePlan(from: score, handAssignments: assignments)
        #expect(!plan.noteEvents.isEmpty && plan.noteEvents.allSatisfy { $0.handAssignment.hand == hand })
        let value = VisualNotationModel(
            measureSpans: score.measures.map(MusicXMLCoreMapping.measure),
            projection: try ScoreNotationProjection(sourceScore: score).associatingPerformance(
                plan: plan, sourceScore: score, performedScore: score),
            overlay: .empty,
            context: .init(attributeTimeline: try MusicXMLCoreMapping.attributeTimeline(score), atTick: 0))
        #expect(value.projection.fallbacks.isEmpty)
        #expect(value.projection.sourceNotes.count == pitches.count)
        guard let active else { return value }
        let occurrence = value.projection.performedOccurrences[active]
        return VisualNotationModel(prepared: value.prepared,
            overlay: .init(activeEventIDs: Set(occurrence.performanceEventIDs), activeTickRange: nil), context: value.context)
    }

    for width in [480, 800, 1600] {
        for theme: ColorScheme in [.light, .dark] {
            let viewport = CGSize(width: CGFloat(width), height: 320)
            func snapshot(_ value: VisualNotationModel, name: String? = nil) throws -> VisualSnapshot {
                let imageURL = width == 800 ? name.flatMap { output?.appending(path: "\(theme)-\($0).png") } : nil
                return try visualSnapshot(model: value, scrollTick: 0, imageURL: imageURL, viewport: viewport,
                    fullCanvas: true, inspectColors: true, colorScheme: theme)
            }
            for shape in ["rectangle", "cluster"] {
                let pitches = shape == "rectangle" ? ["G"] : ["E", "G", "B"]
                let filled = try snapshot(model(shape: shape, pitches: pitches, filled: true), name: "\(shape)-filled")
                let defaultFill = try snapshot(model(shape: shape, pitches: pitches, filled: nil))
                let hollow = try snapshot(model(shape: shape, pitches: pitches, filled: false), name: "\(shape)-hollow")
                let hollowHalf = try snapshot(model(shape: shape, pitches: pitches, filled: nil, type: "half"))
                let explicitHalf = try snapshot(model(shape: shape, pitches: pitches, filled: false, type: "half"))
                let parenthesized = try snapshot(model(shape: shape, pitches: pitches, filled: true, parentheses: true), name: "\(shape)-parenthesized")
                let absent = try snapshot(model(shape: "none", pitches: pitches, filled: nil))
                let transparent = try snapshot(model(shape: shape, pitches: pitches, filled: true, color: "#00FF0000"))
                let red = try #require(filled.chromaticInk?.red)
                let hollowRed = try #require(hollow.chromaticInk?.red)
                #expect(red > hollowRed && hollowRed > 0)
                #expect(filled.hash == defaultFill.hash)
                #expect(hollowHalf.hash == explicitHalf.hash)
                #expect(filled.hash != absent.hash && hollow.hash != absent.hash)
                #expect(parenthesized.chromaticInk?.red ?? 0 > red)
                #expect(transparent.chromaticInk?.red == 0)
                if shape == "cluster" {
                    let singleton = try snapshot(model(shape: shape, pitches: ["G"], filled: true))
                    #expect(red > (singleton.chromaticInk?.red ?? 0) * 2)
                    let owner = try snapshot(model(shape: shape, pitches: pitches, filled: true, active: 0))
                    let member = try snapshot(model(shape: shape, pitches: pitches, filled: true, active: 2), name: "cluster-highlighted")
                    #expect(owner.hash == member.hash && owner.hash != filled.hash)
                    #expect(member.chromaticInk?.yellow ?? 0 > 0)
                }
                print("NOTATION_PRIMITIVE_HEAD_PROBE|\(shape)|width=\(width)|theme=\(theme)|filled=\(filled.hash)|hollow=\(hollow.hash)|red=\(red)|hollowRed=\(hollowRed)")
            }
        }
    }
}

@MainActor
@Test
func notationClusterTextKeepsOneBodyAndAllWrittenLabels() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = notationTestTemporaryDirectory.appending(path: "PianoNotationClusterText")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_CLUSTER_TEXT_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }

    func model(family: String, labels: Int, color: String = "#FF0000", active: Int? = nil) throws -> VisualNotationModel {
        let names: [String?]
        switch family {
        case "square": names = Array(repeating: "noteheadClusterSquareWhite", count: 3)
        case "round": names = Array(repeating: "noteheadClusterRoundBlack", count: 3)
        case "fixed": names = Array(repeating: "noteheadClusterHalf2nd", count: 2)
        case "component": names = ["noteheadClusterHalfBottom", "noteheadClusterHalfMiddle", "noteheadClusterHalfTop"]
        default: names = Array(repeating: nil, count: 3)
        }
        let pitches = names.count == 2 ? ["C", "D"] : ["C", "D", "G"]
        let notes = names.indices.map { index -> String in
            let head = names[index].map { "<notehead color=\"\(color)\" smufl=\"\($0)\">other</notehead>" }
                ?? "<notehead color=\"\(color)\" filled=\"yes\">cluster</notehead>"
            let text = labels == 2 || (labels == 1 && index == 1)
                ? "<notehead-text><display-text color=\"#0000FF\">\(index == 1 ? "EXTENDED" : "C\(index)")</display-text><accidental-text color=\"#00FF00\">sharp</accidental-text></notehead-text>" : ""
            return "<note>\(index == 0 ? "" : "<chord/>")<pitch><step>\(pitches[index])</step><octave>4</octave></pitch><duration>2</duration><type>half</type><stem>none</stem>\(head)\(text)</note>"
        }.joined()
        let xml = """
            <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
            <part id="P1"><measure number="1"><attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
            \(notes)</measure></part></score-partwise>
            """
        let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        let hand: ScoreHand = .right
        let assignments = Dictionary(uniqueKeysWithValues: try score.notes.map {
            (MusicXMLCoreMapping.noteID(try #require($0.sourceID)),
             ScoreHandAssignment(hand: hand, provenance: .user))
        })
        let plan = makeTestScorePerformancePlan(from: score, handAssignments: assignments)
        #expect(!plan.noteEvents.isEmpty && plan.noteEvents.allSatisfy { $0.handAssignment.hand == hand })
        let value = VisualNotationModel(
            measureSpans: score.measures.map(MusicXMLCoreMapping.measure),
            projection: try ScoreNotationProjection(sourceScore: score).associatingPerformance(
                plan: plan, sourceScore: score, performedScore: score),
            overlay: .empty,
            context: .init(attributeTimeline: try MusicXMLCoreMapping.attributeTimeline(score), atTick: 0))
        #expect(value.projection.fallbacks.isEmpty)
        guard let active else { return value }
        return VisualNotationModel(prepared: value.prepared,
            overlay: .init(activeEventIDs: Set(value.projection.performedOccurrences[active].performanceEventIDs), activeTickRange: nil), context: value.context)
    }

    for width in [480, 800, 1600] {
        for theme: ColorScheme in [.light, .dark] {
            let viewport = CGSize(width: CGFloat(width), height: 320)
            for family in ["primitive", "square", "round", "fixed", "component"] {
                func snapshot(labels: Int, color: String = "#FF0000", active: Int? = nil, name: String? = nil) throws -> VisualSnapshot {
                    let imageURL = width == 800 ? name.flatMap { output?.appending(path: "\(theme)-\(family)-\($0).png") } : nil
                    return try visualSnapshot(model: model(family: family, labels: labels, color: color, active: active),
                        scrollTick: 0, imageURL: imageURL, viewport: viewport, fullCanvas: true, inspectColors: true, colorScheme: theme)
                }
                let plain = try snapshot(labels: 0)
                let memberOnly = try snapshot(labels: 1, name: "member")
                let all = try snapshot(labels: 2, name: "all")
                let half = try snapshot(labels: 2, color: "#80FF0000", name: "half")
                let transparent = try snapshot(labels: 2, color: "#00FF0000")
                let owner = try snapshot(labels: 2, active: 0)
                let activeMember = try snapshot(labels: 2, active: 1, name: "active")
                let red = try #require(all.chromaticInk?.red)
                let blue = try #require(all.chromaticInk?.blueOverGreen)
                let halfRed = try #require(half.chromaticInk?.red)
                #expect(plain.hash != memberOnly.hash && memberOnly.hash != all.hash)
                #expect(red > 0 && blue > (memberOnly.chromaticInk?.blueOverGreen ?? 0))
                #expect((all.chromaticInk?.green ?? 0) > 0)
                #expect(Double(halfRed) > Double(red) * 0.42 && Double(halfRed) < Double(red) * 0.58)
                #expect(transparent.chromaticInk?.red == 0 && transparent.chromaticInk?.blueOverGreen == 0)
                #expect(owner.hash == activeMember.hash && owner.hash != all.hash)
                #expect((activeMember.chromaticInk?.yellow ?? 0) > 0)
                print("NOTATION_CLUSTER_TEXT|\(family)|\(width)|\(theme)|\(plain.hash)|\(memberOnly.hash)|\(all.hash)|\(owner.hash)|\(activeMember.hash)|red=\(red)|halfRed=\(halfRed)|blue=\(blue)")
            }
        }
    }
}


@MainActor
@Test
func notationTextFontSizesSurviveNativeHeadFitting() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = notationTestTemporaryDirectory.appending(path: "PianoNotationTextSize")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_TEXT_SIZE_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }
    let cases: [(String, String, Double)] = [("automatic", "", 1), ("half", "font-size=\"4.5\"", 0.5),
        ("normal", "font-size=\"9\"", 1), ("double", "font-size=\"18\"", 2),
        ("xx-small", "font-size=\"xx-small\"", 0.6), ("x-small", "font-size=\"x-small\"", 0.75),
        ("small", "font-size=\"small\"", 0.85), ("medium", "font-size=\"medium\"", 1),
        ("large", "font-size=\"large\"", 1.2), ("x-large", "font-size=\"x-large\"", 1.44),
        ("xx-large", "font-size=\"xx-large\"", 1.73)]
    for size in [ScoreNoteSize.full, .cue, .graceCue, .large] {
        let models = try cases.map { name, attributes, ratio in
            (name, ratio, try ruleVisualModel(xml: """
                <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                <part id="P1"><measure number="1"><attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
                <note><pitch><step>G</step><octave>4</octave></pitch><duration>1</duration><type size="\(size.rawValue)">quarter</type><stem>none</stem>
                <notehead color="#FF0000">normal</notehead><notehead-text><accidental-text color="#0000FF" \(attributes)>sharp</accidental-text></notehead-text></note>
                </measure></part></score-partwise>
                """, tick: 0))
        }
        for width in [480, 800, 1600] {
            let viewport = CGSize(width: CGFloat(width), height: 320)
            for theme: ColorScheme in [.light, .dark] {
                var baseline: CGRect?
                var hashes: [String: String] = [:]
                for (name, ratio, model) in models {
                    #expect(model.projection.fallbacks.isEmpty)
                    let presentation = GrandStaffNotationPresentationViewModel().makePresentation(size: viewport, lineSpacing: 22,
                        prepared: model.prepared, overlay: model.overlay,
                        context: model.context, focusedHand: nil, scrollTick: 0)
                    let item = try #require(presentation.notationLayout.items.first)
                    guard case let .text(ink) = item.noteheadInk else { Issue.record("Missing font-size ink"); continue }
                    let box = ink.runs[0].path.cgPath.boundingBoxOfPath
                    if baseline == nil { baseline = box }
                    let reference = try #require(baseline)
                    #expect(abs(box.height / reference.height - ratio) < 0.005)
                    #expect(abs(box.width / reference.width - ratio) < 0.005)
                    let imageURL = width == 800 && size == .full ? output?.appending(path: "\(name)-\(theme).png") : nil
                    let snapshot = try visualSnapshot(model: model, scrollTick: 0, preparedPresentation: presentation,
                        imageURL: imageURL, viewport: viewport, fullCanvas: true, inspectColors: true, colorScheme: theme)
                    #expect((snapshot.chromaticInk?.blueOverGreen ?? 0) > 0, "\(name) / \(size.rawValue) / \(width) / \(theme)")
                    hashes[name] = snapshot.hash
                    print("NOTATION_TEXT_SIZE|\(name)|\(size.rawValue)|\(width)|\(theme)|\(ratio)|\(box.width)|\(box.height)|\(snapshot.hash)")
                }
                #expect(hashes["automatic"] == hashes["normal"] && hashes["normal"] == hashes["medium"])
                #expect(Set(["automatic", "half", "double", "xx-small", "x-small", "small", "large", "x-large", "xx-large"].compactMap { hashes[$0] }).count == 9)
            }
        }
    }
}
