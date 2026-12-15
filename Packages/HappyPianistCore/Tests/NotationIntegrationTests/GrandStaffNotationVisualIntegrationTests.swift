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

private let notationVisualRuleProbes: [NotationVisualRuleProbe] = [
    .init(rule: "T4 sfz", file: "direction-semantics", source: "<direction placement=\"below\"><direction-type><dynamics><sfz/></dynamics></direction-type><staff>1</staff></direction>", control: ""),
    .init(rule: "T4 metronome parentheses", file: "direction-semantics", source: "parentheses=\"yes\"", control: "parentheses=\"no\""),
    .init(rule: "T4 octave line", file: "direction-semantics", source: "<direction placement=\"above\"><direction-type><octave-shift type=\"down\" size=\"8\" number=\"2\"/></direction-type><staff>1</staff></direction>", control: "", additionalRemovals: ["<direction placement=\"above\"><direction-type><octave-shift type=\"stop\" size=\"8\" number=\"2\"/></direction-type><staff>1</staff></direction>"]),
    .init(rule: "T4 sostenuto", file: "direction-semantics", source: "<direction placement=\"below\"><direction-type><pedal type=\"sostenuto\" number=\"2\" line=\"yes\" sign=\"yes\"/></direction-type><staff>2</staff></direction>", control: "", additionalRemovals: ["<direction placement=\"below\"><direction-type><pedal type=\"stop\" number=\"2\" line=\"yes\" sign=\"no\"/></direction-type><staff>2</staff></direction>"]),
    .init(rule: "T4 pedal line and sign", file: "direction-semantics", source: "line=\"yes\" sign=\"no\"", control: "line=\"no\" sign=\"yes\"", secondMeasure: true),
    .init(rule: "T4 double barline", file: "direction-semantics", source: "<bar-style>light-light</bar-style>", control: "<bar-style>regular</bar-style>"),
    .init(rule: "T4 common time sign", file: "direction-semantics", source: " symbol=\"common\"", control: ""),
]

// Explicit Red gate until the corresponding implementation tasks repair each
// rule. Source and control are schema-checked outside the simulator; the only
// changed token must result in a different picture (or no picture for hidden
// notation). A different hash alone is not the final semantic acceptance test.
@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1"),
      arguments: notationVisualRuleProbes)
private func notationSourceRuleChangesPixels(_ probe: NotationVisualRuleProbe) throws {
    try compareNotationSourceRulePixels(probe)
}
@MainActor
@Test
func notationFeatheredBeamsPreserveWrittenFanAndTiming() throws {
    // The historical probe has only one beam level, hence no secondary line to fan.
    try compareNotationSourceRulePixels(.init(rule: "T3 single beam must not invent secondary ink",
        file: "note-semantics", source: " fan=\"accel\"", control: "", expectsDifference: false))
    let url = testFixtureURL("NotationFidelity/ReferenceScores/feathered-beam-notation.musicxml")
    let xml = try String(contentsOf: url, encoding: .utf8)
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let plan = makeTestScorePerformancePlan(from: score)
    let names = ["accel", "rit", "mixed", "parallel", "stop", "secondary"]
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = notationTestTemporaryDirectory.appending(path: "PianoNotationFeatheredBeam")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_FEATHERED_BEAM_OUTPUT|\(directory.path)")
        output = directory
    } else {
        output = nil
    }
    for (index, name) in names.enumerated() {
        let start = try #require(xml.range(of: "<measure number=\"\(index + 1)\">"))
        let end = try #require(xml.range(of: "</measure>", range: start.upperBound..<xml.endIndex))
        let range = start.lowerBound..<end.upperBound
        let measure = String(xml[range])
        let stripped = measure.replacingOccurrences(of: " fan=\"[^\"]+\"", with: "", options: .regularExpression)
        #expect(stripped != measure)
        var control = xml
        control.replaceSubrange(range, with: stripped)
        let controlScore = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(control.utf8))
        #expect(makeTestScorePerformancePlan(from: controlScore).noteEvents == plan.noteEvents)
        let tick = index * ScoreTimebase.ticksPerQuarter + ScoreTimebase.ticksPerQuarter / 2
        let sourceModel = try ruleVisualModel(xml: xml, tick: tick)
        let controlModel = try ruleVisualModel(xml: control, tick: tick)
        for width in [480.0, 800.0, 1600.0] {
            let viewport = CGSize(width: width, height: 320)
            let sourceURL = width == 800 ? output?.appending(path: "\(name)-source.png") : nil
            let controlURL = width == 800 ? output?.appending(path: "\(name)-control.png") : nil
            let actual = try visualSnapshot(model: sourceModel, scrollTick: Double(tick),
                imageURL: sourceURL, viewport: viewport, fullCanvas: true)
            let comparison = try visualSnapshot(model: controlModel, scrollTick: Double(tick),
                imageURL: controlURL, viewport: viewport, fullCanvas: true)
            #expect(actual.sampledInkPixelCount > 100 && comparison.sampledInkPixelCount > 100)
            #expect((actual.hash != comparison.hash) == (name != "parallel"), Comment(rawValue: "\(name) \(width)"))
            print("NOTATION_FEATHERED_BEAM_PROBE|\(name)|width=\(width)|source=\(actual.hash)|control=\(comparison.hash)")
        }
    }
}

@MainActor
@Test
func notationCrossMeasureBeamOccurrencesKeepHiddenFanAndContinuousInk() throws {
    let url = testFixtureURL("NotationFidelity/ReferenceScores/cross-measure-beam-notation.musicxml")
    let xml = try String(contentsOf: url, encoding: .utf8)
    let parallel = xml.replacingOccurrences(of: " fan=\"accel\"", with: "")
    let barline = try #require(xml.range(of: "</measure>"))
    let continuation = "<beam number=\"1\">continue</beam><beam number=\"2\">continue</beam>"
    let end = continuation.replacingOccurrences(of: "continue", with: "end")
    let begin = continuation.replacingOccurrences(of: "continue", with: "begin")
    var first = String(xml[..<barline.lowerBound])
    var second = String(xml[barline.lowerBound...])
    let previous = try #require(first.range(of: continuation, options: .backwards))
    let following = try #require(second.range(of: continuation))
    first.replaceSubrange(previous, with: end)
    second.replaceSubrange(following, with: begin)
    let split = first + second

    func model(_ input: String, tick: Int) throws -> (VisualNotationModel, ScorePerformancePlan) {
        let written = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(input.utf8))
        let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: written)
        let plan = makeTestScorePerformancePlan(from: expanded)
        let projection = try ScoreNotationProjection(sourceScore: written).associatingPerformance(
        plan: plan, sourceScore: written, performedScore: expanded)
        let timeline = try MusicXMLCoreMapping.attributeTimeline(expanded)
        return (VisualNotationModel(measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure), projection: projection,
            overlay: .empty, context: GrandStaffNotationContext(attributeTimeline: timeline, atTick: tick)), plan)
    }

    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = notationTestTemporaryDirectory.appending(path: "PianoNotationBeamOccurrences")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_BEAM_OCCURRENCE_OUTPUT|\(directory.path)")
        output = directory
    } else {
        output = nil
    }
    for pass in 0..<2 {
        let tick = (pass * 2 + 1) * ScoreTimebase.ticksPerQuarter
        let (source, plan) = try model(xml, tick: tick)
        let (withoutFan, parallelPlan) = try model(parallel, tick: tick)
        let (withoutContinuousGroup, splitPlan) = try model(split, tick: tick)
        #expect(plan.noteEvents == parallelPlan.noteEvents)
        #expect(plan.noteEvents == splitPlan.noteEvents)
        let geometry = GrandStaffNotationLayoutService().makeLayout(prepared: source.prepared, viewportWidthStaffSpaces: 2_000, scrollTick: 0)
        #expect(geometry.beams.count == 2)
        #expect(geometry.beams.allSatisfy { $0.chordIDs.count == 7 && $0.fanSpacingByChordID.count == 7 })
        for width in [480.0, 800.0, 1600.0] {
            let viewport = CGSize(width: width, height: 320)
            let prefix = "pass-\(pass)"
            let actual = try visualSnapshot(model: source, scrollTick: Double(tick),
                imageURL: width == 800 ? output?.appending(path: "\(prefix)-source.png") : nil,
                viewport: viewport, fullCanvas: true)
            let flat = try visualSnapshot(model: withoutFan, scrollTick: Double(tick),
                imageURL: width == 800 ? output?.appending(path: "\(prefix)-parallel.png") : nil,
                viewport: viewport, fullCanvas: true)
            let disconnected = try visualSnapshot(model: withoutContinuousGroup, scrollTick: Double(tick),
                imageURL: width == 800 ? output?.appending(path: "\(prefix)-split.png") : nil,
                viewport: viewport, fullCanvas: true)
            #expect(actual.sampledInkPixelCount > 100 && flat.sampledInkPixelCount > 100 && disconnected.sampledInkPixelCount > 100)
            #expect(actual.hash != flat.hash)
            #expect(actual.hash != disconnected.hash)
            print("NOTATION_BEAM_OCCURRENCE_PROBE|pass=\(pass)|width=\(width)|source=\(actual.hash)|parallel=\(flat.hash)|split=\(disconnected.hash)")
        }
    }
}

@MainActor
@Test
func notationFingeringSubstitutionAndAlternateMarksUseVisibleInk() throws {
    try compareNotationSourceRulePixels(.init(rule: "T3 finger substitution", file: "note-semantics",
        source: "substitution=\"yes\"", control: "substitution=\"no\""))
    let xml = try String(contentsOf: testFixtureURL("NotationFidelity/ReferenceScores/fingering-notation.musicxml"), encoding: .utf8)
    let controls = [
        ("substitution", xml.replacingOccurrences(of: "substitution=\"yes\"", with: "substitution=\"no\"")),
        ("alternate", xml.replacingOccurrences(of: "alternate=\"yes\"", with: "alternate=\"no\"")),
        ("hidden", xml.replacingOccurrences(of: " print-object=\"no\"", with: ""))
    ]
    for (rule, control) in controls {
        let tick = rule == "hidden" ? 2 * ScoreTimebase.ticksPerQuarter : 0
        let sourceModel = try ruleVisualModel(xml: xml, tick: tick)
        let controlModel = try ruleVisualModel(xml: control, tick: tick)
        for width in [480.0, 800.0, 1600.0] {
            let viewport = CGSize(width: width, height: 320)
            let actual = try visualSnapshot(model: sourceModel, scrollTick: Double(tick), viewport: viewport, fullCanvas: true)
            let comparison = try visualSnapshot(model: controlModel, scrollTick: Double(tick), viewport: viewport, fullCanvas: true)
            #expect(actual.sampledInkPixelCount > 100 && comparison.sampledInkPixelCount > 100)
            #expect(actual.hash != comparison.hash, "\(rule) \(width)")
            print("NOTATION_FINGERING_PROBE|\(rule)|width=\(width)|source=\(actual.hash)|control=\(comparison.hash)")
        }
    }
}

@MainActor
@Test
func notationNonArpeggiateBracketsPreserveWrittenEndpoints() throws {
    try compareNotationSourceRulePixels(.init(
        rule: "T3 non-arpeggiate", file: "note-semantics",
        source: "<notations><non-arpeggiate type=\"bottom\" number=\"1\"/></notations>",
        control: "", additionalRemovals: ["<notations><non-arpeggiate type=\"top\" number=\"1\"/></notations>"],
        secondMeasure: true
    ))
    let xml = try String(contentsOf: testFixtureURL("NotationFidelity/ReferenceScores/non-arpeggiate-notation.musicxml"), encoding: .utf8)
    let control = xml.replacingOccurrences(of: "<non-arpeggiate[^>]*/>", with: "", options: .regularExpression)
    for tick in [0, ScoreTimebase.ticksPerQuarter] {
        let sourceModel = try ruleVisualModel(xml: xml, tick: tick)
        let controlModel = try ruleVisualModel(xml: control, tick: tick)
        for width in [480.0, 800.0, 1600.0] {
            let viewport = CGSize(width: width, height: 320)
            let actual = try visualSnapshot(model: sourceModel, scrollTick: Double(tick), viewport: viewport, fullCanvas: true)
            let comparison = try visualSnapshot(model: controlModel, scrollTick: Double(tick), viewport: viewport, fullCanvas: true)
            #expect(actual.sampledInkPixelCount > 100 && comparison.sampledInkPixelCount > 100)
            #expect(actual.hash != comparison.hash)
            print("NOTATION_NONARPEGGIATE_PROBE|tick=\(tick)|width=\(width)|source=\(actual.hash)|control=\(comparison.hash)")
        }
    }
}

@MainActor
@Test
func notationDoubleTremolosPreserveDetachedStrokesAcrossWrittenOccurrences() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = notationTestTemporaryDirectory.appending(path: "PianoNotationDoubleTremolos")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_DOUBLE_TREMOLO_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }
    let widths = [480.0, 800.0, 1600.0]
    func xml(type: String, duration: Int, stem: String, strokes: Int, hidden: Bool) -> String {
        let attrs = hidden ? " print-object=\"no\"" : ""
        func note(_ step: String, role: String) -> String {
            """
            <note><pitch><step>\(step)</step><octave>4</octave></pitch><duration>\(duration)</duration><voice>1</voice>
            <type>\(type)</type><time-modification><actual-notes>2</actual-notes><normal-notes>1</normal-notes></time-modification>
            <stem>\(stem)</stem><staff>1</staff><notations\(attrs)><ornaments><tremolo type="\(role)">\(strokes)</tremolo></ornaments></notations></note>
            """
        }
        return """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1" implicit="yes"><attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time>
        <staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        \(note("C", role: "start"))\(note("G", role: "stop"))</measure></part></score-partwise>
        """
    }
    let variants = [("half", 4, "up"), ("half", 4, "down"), ("whole", 8, "none"), ("eighth", 1, "up"), ("eighth", 1, "down")]
    for (type, duration, stem) in variants {
        let tick = duration * ScoreTimebase.ticksPerQuarter / 8
        var hashes: [Double: Set<String>] = [:]
        for strokes in 0...8 {
            let source = try ruleVisualModel(xml: xml(type: type, duration: duration, stem: stem, strokes: strokes, hidden: false), tick: tick)
            let control = try ruleVisualModel(xml: xml(type: type, duration: duration, stem: stem, strokes: strokes, hidden: true), tick: tick)
            for width in widths {
                let viewport = CGSize(width: width, height: 320)
                let prefix = "\(type)-\(stem)-\(strokes)"
                let actual = try visualSnapshot(model: source, scrollTick: Double(tick),
                    imageURL: width == 800 ? output?.appending(path: "\(prefix).png") : nil,
                    viewport: viewport, fullCanvas: true)
                let hidden = try visualSnapshot(model: control, scrollTick: Double(tick), viewport: viewport, fullCanvas: true)
                #expect(actual.sampledInkPixelCount > 100 && hidden.sampledInkPixelCount > 100)
                #expect((actual.hash == hidden.hash) == (strokes == 0))
                #expect(hashes[width, default: []].insert(actual.hash).inserted)
                print("NOTATION_DOUBLE_TREMOLO_PROBE|type=\(type)|stem=\(stem)|count=\(strokes)|width=\(width)|source=\(actual.hash)|hidden=\(hidden.hash)")
            }
        }
        #expect(hashes.values.allSatisfy { $0.count == 9 })
    }
    let fixture = try String(contentsOf: testFixtureURL("NotationFidelity/ReferenceScores/double-tremolo-notation.musicxml"), encoding: .utf8)
    let written = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(fixture.utf8))
    let control = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(fixture.replacingOccurrences(of: "<notations>", with: "<notations print-object=\"no\">").utf8))
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: written)
    let comparison = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: control)
    let plan = makeTestScorePerformancePlan(from: expanded)
    let controlPlan = makeTestScorePerformancePlan(from: comparison)
    #expect(plan.noteEvents == controlPlan.noteEvents)
    #expect(plan.tempoEvents == controlPlan.tempoEvents)
    #expect(plan.controllerEvents == controlPlan.controllerEvents)
    let projection = try ScoreNotationProjection(sourceScore: written).associatingPerformance(
        plan: plan, sourceScore: written, performedScore: expanded)
    let controlProjection = try ScoreNotationProjection(sourceScore: control).associatingPerformance(
        plan: controlPlan, sourceScore: control, performedScore: comparison)
    let timeline = try MusicXMLCoreMapping.attributeTimeline(expanded)
    try #require(expanded.measures.count == 4)
    for (index, measure) in expanded.measures.enumerated() {
        let range = measure.startTick..<measure.endTick
        let tick = measure.startTick + (measure.endTick - measure.startTick) / 2
        let overlay = ScoreNotationProjection.Overlay(activeEventIDs: [], activeTickRange: range)
        let context = GrandStaffNotationContext(attributeTimeline: timeline, atTick: tick)
        let model = VisualNotationModel(measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure), projection: projection, overlay: overlay, context: context)
        let hidden = VisualNotationModel(measureSpans: comparison.measures.map(MusicXMLCoreMapping.measure), projection: controlProjection, overlay: overlay, context: context)
        for width in widths {
            let viewport = CGSize(width: width, height: 320)
            let actual = try visualSnapshot(model: model, scrollTick: Double(tick),
                imageURL: width == 800 ? output?.appending(path: "measure-\(index)-source.png") : nil,
                viewport: viewport, fullCanvas: true)
            let stripped = try visualSnapshot(model: hidden, scrollTick: Double(tick),
                imageURL: width == 800 ? output?.appending(path: "measure-\(index)-control.png") : nil,
                viewport: viewport, fullCanvas: true)
            #expect(actual.sampledInkPixelCount > 100 && stripped.sampledInkPixelCount > 100)
            #expect(actual.hash != stripped.hash)
            print("NOTATION_DOUBLE_TREMOLO_PROBE|measure=\(index)|width=\(width)|source=\(actual.hash)|hidden=\(stripped.hash)")
        }
    }
}

@MainActor
@Test
func notationSingleTremolosRetainStrokeCountAndUnmeasuredGlyphs() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = notationTestTemporaryDirectory.appending(path: "PianoNotationSingleTremolos")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_SINGLE_TREMOLO_OUTPUT|\(directory.path)")
        output = directory
    } else {
        output = nil
    }
    let widths = [480.0, 800.0, 1600.0]
    func xml(stem: String, mark: String, hidden: Bool = false) -> String {
        """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time>
        <staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><stem>\(stem)</stem><staff>1</staff>
        <notations\(hidden ? " print-object=\"no\"" : "")><ornaments>\(mark)</ornaments></notations></note>
        <note><rest/><duration>3</duration><voice>1</voice><type>half</type><dot/><staff>1</staff></note></measure></part></score-partwise>
        """
    }
    for stem in ["up", "down"] {
        let absent = try ruleVisualModel(xml: xml(stem: stem, mark: ""), tick: 0)
        var hashes: [Double: Set<String>] = [:]
        for count in 0...8 {
            let mark = "<tremolo type=\"single\">\(count)</tremolo>"
            let model = try ruleVisualModel(xml: xml(stem: stem, mark: mark), tick: 0)
            let hidden = try ruleVisualModel(xml: xml(stem: stem, mark: mark, hidden: true), tick: 0)
            for width in widths {
                let viewport = CGSize(width: width, height: 320)
                let actual = try visualSnapshot(model: model, scrollTick: 0,
                    imageURL: width == 800 ? output?.appending(path: "\(stem)-\(count).png") : nil,
                    viewport: viewport, fullCanvas: true)
                let invisible = try visualSnapshot(model: hidden, scrollTick: 0, viewport: viewport, fullCanvas: true)
                let control = try visualSnapshot(model: absent, scrollTick: 0, viewport: viewport, fullCanvas: true)
                #expect(actual.sampledInkPixelCount > 100 && control.sampledInkPixelCount > 100)
                #expect(invisible.hash == control.hash)
                #expect((actual.hash == control.hash) == (count == 0))
                #expect(hashes[width, default: []].insert(actual.hash).inserted)
                print("NOTATION_SINGLE_TREMOLO_PROBE|stem=\(stem)|count=\(count)|width=\(width)|source=\(actual.hash)|control=\(control.hash)|hidden=\(invisible.hash)")
            }
        }
        #expect(hashes.values.allSatisfy { $0.count == 9 })
    }

    let fixture = try String(contentsOf: testFixtureURL("NotationFidelity/ReferenceScores/single-tremolo-notation.musicxml"), encoding: .utf8)
    let written = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(fixture.utf8))
    let hidden = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(fixture.replacingOccurrences(of: "<notations>", with: "<notations print-object=\"no\">").utf8))
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: written)
    let comparison = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: hidden)
    let plan = makeTestScorePerformancePlan(from: expanded)
    let controlPlan = makeTestScorePerformancePlan(from: comparison)
    #expect(plan.noteEvents == controlPlan.noteEvents)
    #expect(plan.tempoEvents == controlPlan.tempoEvents)
    #expect(plan.controllerEvents == controlPlan.controllerEvents)
    let projection = try ScoreNotationProjection(sourceScore: written).associatingPerformance(
        plan: plan, sourceScore: written, performedScore: expanded)
    let controlProjection = try ScoreNotationProjection(sourceScore: hidden).associatingPerformance(
        plan: controlPlan, sourceScore: hidden, performedScore: comparison)
    let timeline = try MusicXMLCoreMapping.attributeTimeline(expanded)
    try #require(expanded.measures.count == 10)
    for (index, measure) in expanded.measures.enumerated() {
        let range = measure.startTick..<measure.endTick
        let tick = measure.startTick + (measure.endTick - measure.startTick) / 2
        let overlay = ScoreNotationProjection.Overlay(activeEventIDs: [], activeTickRange: range)
        let context = GrandStaffNotationContext(attributeTimeline: timeline, atTick: tick)
        let model = VisualNotationModel(measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure), projection: projection, overlay: overlay, context: context)
        let control = VisualNotationModel(measureSpans: comparison.measures.map(MusicXMLCoreMapping.measure), projection: controlProjection, overlay: overlay, context: context)
        for width in widths {
            let viewport = CGSize(width: width, height: 320)
            let actual = try visualSnapshot(model: model, scrollTick: Double(tick),
                imageURL: width == 800 ? output?.appending(path: "measure-\(index)-source.png") : nil,
                viewport: viewport, fullCanvas: true)
            let stripped = try visualSnapshot(model: control, scrollTick: Double(tick),
                imageURL: width == 800 ? output?.appending(path: "measure-\(index)-control.png") : nil,
                viewport: viewport, fullCanvas: true)
            #expect(actual.sampledInkPixelCount > 100 && stripped.sampledInkPixelCount > 100)
            #expect(actual.hash != stripped.hash)
            print("NOTATION_SINGLE_TREMOLO_PROBE|measure=\(index)|width=\(width)|source=\(actual.hash)|control=\(stripped.hash)")
        }
    }
}

@MainActor
@Test
func notationNestedTupletsPreserveOuterAndInnerLayersAcrossOccurrences() throws {
    let xml = try String(contentsOf: testFixtureURL("NotationFidelity/ReferenceScores/nested-tuplet-notation.musicxml"),
        encoding: .utf8)
    let control = xml.replacingOccurrences(
        of: "<tuplet\\s[^>]*number=\"7\"[^>]*?/>|<tuplet\\s[^>]*number=\"7\"[^>]*>[\\s\\S]*?</tuplet>",
        with: "", options: .regularExpression)
    let written = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let withoutOuter = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(control.utf8))
    #expect(written.notes.count == 27 && withoutOuter.notes.count == 27)
    #expect(written.measures.count == 3 && withoutOuter.measures.count == 3)
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: written)
    let comparison = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: withoutOuter)
    let plan = makeTestScorePerformancePlan(from: expanded)
    let controlPlan = makeTestScorePerformancePlan(from: comparison)
    #expect(plan.noteEvents == controlPlan.noteEvents)
    let projection = try ScoreNotationProjection(sourceScore: written).associatingPerformance(
        plan: plan, sourceScore: written, performedScore: expanded)
    let controlProjection = try ScoreNotationProjection(sourceScore: withoutOuter).associatingPerformance(
        plan: controlPlan, sourceScore: withoutOuter, performedScore: comparison)
    let timeline = try MusicXMLCoreMapping.attributeTimeline(expanded)
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = notationTestTemporaryDirectory.appending(path: "PianoNotationNestedTuplets")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_NESTED_TUPLET_OUTPUT|\(directory.path)")
        output = directory
    } else {
        output = nil
    }
    let measures = expanded.measures.map(MusicXMLCoreMapping.measure)
    try #require(measures.count == 6)
    for (index, measure) in measures.enumerated() {
        let range = measure.startTick..<measure.endTick
        let tick = measure.startTick + (measure.endTick - measure.startTick) / 2
        let overlay = ScoreNotationProjection.Overlay(activeEventIDs: [], activeTickRange: range)
        let context = GrandStaffNotationContext(attributeTimeline: timeline, atTick: tick)
        let model = VisualNotationModel(measureSpans: measures, projection: projection, overlay: overlay, context: context)
        let controlModel = VisualNotationModel(measureSpans: comparison.measures.map(MusicXMLCoreMapping.measure), projection: controlProjection,
            overlay: overlay, context: context)
        let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection, overlay: overlay,
            measureSpans: measures, viewportWidthStaffSpaces: 2_000, scrollTick: Double(tick))
        #expect(layout.tuplets.count == (index % 3 == 2 ? 2 : 3))
        #expect(layout.tuplets.filter { $0.numberToken != "7" }.allSatisfy { $0.nestingLevel == 0 })
        if index % 3 != 2 {
            #expect(layout.tuplets.first { $0.numberToken == "7" }?.nestingLevel == (index % 3 == 0 ? 1 : 0))
        }
        for width in [480.0, 800.0, 1600.0] {
            let viewport = CGSize(width: width, height: 320)
            let actual = try visualSnapshot(model: model, scrollTick: Double(tick),
                imageURL: width == 800 ? output?.appending(path: "measure-\(index)-source.png") : nil,
                viewport: viewport, fullCanvas: true)
            let stripped = try visualSnapshot(model: controlModel, scrollTick: Double(tick),
                imageURL: width == 800 ? output?.appending(path: "measure-\(index)-control.png") : nil,
                viewport: viewport, fullCanvas: true)
            #expect(actual.sampledInkPixelCount > 100 && stripped.sampledInkPixelCount > 100)
            #expect((actual.hash == stripped.hash) == (index % 3 == 2))
            print("NOTATION_NESTED_TUPLET_PROBE|measure=\(index)|width=\(width)|source=\(actual.hash)|control=\(stripped.hash)")
        }
    }
}

@MainActor
@Test
func notationTupletDisplayIsIndependentOfPerformedRatio() throws {
    try compareNotationSourceRulePixels(.init(
        rule: "T3 tuplet ratio", file: "note-semantics",
        source: "show-number=\"both\"", control: "show-number=\"actual\""
    ))
    let xml = try String(contentsOf: testFixtureURL("NotationFidelity/ReferenceScores/tuplet-notation.musicxml"), encoding: .utf8)
    let probes: [(String, String, String)] = [
        ("hidden-number", "show-number=\"none\"", "show-number=\"actual\""),
        ("ratio", "show-number=\"both\"", "show-number=\"actual\""),
        ("unit-types", "show-type=\"both\"", "show-type=\"none\""),
        ("explicit-count", "<tuplet-number>5</tuplet-number>", "<tuplet-number>7</tuplet-number>"),
        ("dot", "<tuplet-dot/>", ""),
        ("curved", "bracket=\"yes\" show-number=\"both\"", "bracket=\"yes\" line-shape=\"curved\" show-number=\"both\""),
        ("bracket", "bracket=\"yes\" show-number=\"both\"", "bracket=\"no\" show-number=\"both\"")
    ]
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let plan = makeTestScorePerformancePlan(from: score)
    let tick = ScoreTimebase.ticksPerQuarter
    let sourceModel = try ruleVisualModel(score: score, plan: plan, tick: tick)
    let references = try referenceSnapshots(sourceModel, scrollTick: Double(tick))
    for (name, token, replacement) in probes {
        try #require(xml.components(separatedBy: token).count == 2)
        let control = xml.replacingOccurrences(of: token, with: replacement)
        let controlScore = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(control.utf8))
        let controlPlan = makeTestScorePerformancePlan(from: controlScore)
        #expect(controlPlan.noteEvents == plan.noteEvents)
        let controlModel = try ruleVisualModel(score: controlScore, plan: controlPlan, tick: tick)
        for (width, actual) in references {
            let viewport = CGSize(width: CGFloat(width), height: 320)
            let comparison = try visualSnapshot(model: controlModel, scrollTick: Double(tick), viewport: viewport, fullCanvas: true)
            #expect(actual.sampledInkPixelCount > 100 && comparison.sampledInkPixelCount > 100)
            #expect(actual.hash != comparison.hash, Comment(rawValue: name))
            print("NOTATION_TUPLET_PROBE|\(name)|width=\(Double(width))|source=\(actual.hash)|control=\(comparison.hash)")
        }
    }
}
