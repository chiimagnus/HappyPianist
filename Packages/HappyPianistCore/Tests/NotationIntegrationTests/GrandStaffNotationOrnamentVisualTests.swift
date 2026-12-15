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

private let fermataVisualRuleProbes: [NotationVisualRuleProbe] = [
    .init(rule: "T4 hidden notation", file: "direction-semantics", source: "<notations print-object=\"no\"><fermata>normal</fermata></notations>", control: "", secondMeasure: true, expectsDifference: false),
    .init(rule: "T3 square fermata", file: "note-semantics", source: "type=\"inverted\">square</fermata>", control: "type=\"inverted\">normal</fermata>"),
    .init(rule: "T3 inverted fermata", file: "note-semantics", source: "type=\"inverted\">square</fermata>", control: "type=\"upright\">square</fermata>"),
]
private let trillVisualRuleProbe: NotationVisualRuleProbe = .init(rule: "T3 trill", file: "note-semantics", source: "<ornaments><trill-mark placement=\"above\"/></ornaments>", control: "")

private let restPositionVisualRuleProbe: NotationVisualRuleProbe = .init(rule: "T3 rest position", file: "note-semantics", source: "<rest><display-step>A</display-step><display-octave>5</display-octave></rest>", control: "<rest/>", secondMeasure: true)

private let graceSlashVisualRuleProbe: NotationVisualRuleProbe = .init(rule: "T3 grace slash", file: "note-semantics", source: "slash=\"yes\"", control: "slash=\"no\"", secondMeasure: true)
@MainActor
@Test(arguments: fermataVisualRuleProbes)
private func notationFermataSourceRuleChangesPixels(_ probe: NotationVisualRuleProbe) throws {
    try compareNotationSourceRulePixels(probe)
}
@MainActor
@Test
func notationEveryFermataShapeAndOrientationUsesDistinctInkAndStablePlayback() throws {
    // Independent source tokens and SMuFL reference values: do not derive expected
    // glyphs from the production shape resolver.
    let shapes: [(String, UInt32, UInt32)] = [
        ("normal", 0xE4C0, 0xE4C1), ("angled", 0xE4C4, 0xE4C5),
        ("square", 0xE4C6, 0xE4C7), ("double-angled", 0xE4C2, 0xE4C3),
        ("double-square", 0xE4C8, 0xE4C9), ("double-dot", 0xE4CA, 0xE4CB),
        ("half-curve", 0xE4CC, 0xE4CD), ("curlew", 0xE4D6, 0xE4D6),
    ]
    func xml(fermata: String, restFermata: String = "", hidden: Bool = false) -> String {
        """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1">
        <attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves>
        <clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        <barline location="left"><repeat direction="forward"/></barline>
        <note><pitch><step>C</step><octave>3</octave></pitch><duration>1</duration><voice>2</voice><type>quarter</type><staff>2</staff>
          <notations\(hidden ? " print-object=\"no\"" : "")>\(fermata)</notations></note>
        <note><rest/><duration>1</duration><voice>2</voice><type>quarter</type><staff>2</staff>\(restFermata)</note>
        <note><pitch><step>G</step><octave>3</octave></pitch><duration>2</duration><voice>2</voice><type>half</type><staff>2</staff></note>
        <barline location="right"><repeat direction="backward"/></barline></measure></part></score-partwise>
        """
    }
    let q = ScoreTimebase.ticksPerQuarter
    let controlXML = xml(fermata: "<fermata/>")
    let controlScore = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(controlXML.utf8))
    let controlPlan = makeTestScorePerformancePlan(from: controlScore)
    var hashes: [Int: Set<String>] = [:]
    for (shape, aboveCode, belowCode) in shapes {
        for (type, code) in [("upright", aboveCode), ("inverted", belowCode)] {
            let sourceXML = xml(fermata: "<fermata type=\"\(type)\">\(shape)</fermata>")
            let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(sourceXML.utf8))
            let plan = makeTestScorePerformancePlan(from: score)
            #expect(plan.noteEvents == controlPlan.noteEvents)
            #expect(plan.controllerEvents == controlPlan.controllerEvents)
            #expect(plan.tempoEvents == controlPlan.tempoEvents)
            let model = try ruleVisualModel(xml: sourceXML, tick: 0)
            let source = try #require(model.projection.marks.first { $0.kind == .fermata })
            #expect(score.fermataEvents.first?.appearance?.shapeToken == shape)
            #expect(source.fermataAppearance?.shape?.rawValue == shape)
            #expect(score.fermataEvents.first?.appearance?.style.sourceAttributes.sourceValue(for: "type") == type)
            #expect(source.fermataAppearance?.orientation?.rawValue == type)
            #expect(source.attachedNoteID?.sourceID == score.notes[0].sourceID.map(MusicXMLCoreMapping.noteID))
            let layout = GrandStaffNotationLayoutService().makeLayout(
                prepared: model.prepared,
                context: model.context, viewportWidthStaffSpaces: 240, scrollTick: 0
            )
            let mark = try #require(layout.marks.first { $0.kind == .fermata })
            #expect(mark.id == source.id)
            #expect(mark.glyphToken?.smuflCodePoint == code)
            #expect(mark.placement == (type == "upright" ? .above : .below))
            #expect(mark.staffNumber == 2)
            let attached = try #require(layout.items.first { $0.occurrenceID == source.attachedNoteID?.description })
            #expect(mark.minimumStaffStep == attached.staffStep)
            #expect(mark.maximumStaffStep == attached.staffStep)
            for width in [480, 800, 1600] {
                let snapshot = try visualSnapshot(
                    model: model, scrollTick: 0,
                    viewport: CGSize(width: CGFloat(width), height: 320), fullCanvas: true
                )
                #expect(snapshot.sampledInkPixelCount > 100)
                let inserted = hashes[width, default: []].insert(snapshot.hash).inserted
                #expect(inserted,
                        Comment(rawValue: "Duplicate ink: \(shape), \(type), \(width)"))
                print("NOTATION_FERMATA_PROBE|\(shape)|\(type)|\(width)|\(snapshot.description)")
            }
        }
    }
    #expect(hashes.values.allSatisfy { $0.count == 16 })

    let multiple = xml(fermata: "<fermata type=\"upright\">angled</fermata><fermata type=\"inverted\">square</fermata>",
                       restFermata: "<notations><fermata>double-dot</fermata></notations>")
    let written = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(multiple.utf8))
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: written)
    let projection = try ScoreNotationProjection(sourceScore: written).associatingPerformance(
        plan: makeTestScorePerformancePlan(from: expanded), sourceScore: written, performedScore: expanded)
    let signs = projection.marks.filter { $0.kind == .fermata }
    #expect(signs.count == 6)
    #expect(Set(signs.map(\.id)).count == 6)
    #expect(signs.map(\.tick) == [0, 0, q, 4*q, 4*q, 5*q])
    let repeatedLayout = GrandStaffNotationLayoutService().makeLayout(
        projection: projection, measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 240, scrollTick: Double(3*q)
    )
    let restMark = try #require(repeatedLayout.marks.first { $0.kind == .fermata && $0.tick == q })
    let rest = try #require(repeatedLayout.rests.first { $0.tick == q })
    #expect(restMark.staffNumber == rest.staffNumber && restMark.minimumStaffStep == rest.staffStep)
    #expect(restMark.maximumStaffStep == rest.staffStep)

    let hiddenXML = xml(fermata: "<fermata>square</fermata>", hidden: true)
    let hiddenScore = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(hiddenXML.utf8))
    let hiddenModel = try ruleVisualModel(xml: hiddenXML, tick: 0)
    #expect(hiddenScore.fermataEvents.first?.appearance?.isPrintObjectVisible == false)
    #expect(hiddenModel.projection.marks.first { $0.kind == .fermata }?.fermataAppearance?.isPrintObjectVisible == false)
    #expect(makeTestScorePerformancePlan(from: hiddenScore).noteEvents == controlPlan.noteEvents)
    let absent = try ruleVisualModel(xml: xml(fermata: ""), tick: 0)
    for width in [480, 800, 1600] {
        let viewport = CGSize(width: CGFloat(width), height: 320)
        #expect(try visualSnapshot(model: hiddenModel, scrollTick: 0, viewport: viewport, fullCanvas: true).hash
            == visualSnapshot(model: absent, scrollTick: 0, viewport: viewport, fullCanvas: true).hash)
    }
    let invalidXML = xml(fermata: "<fermata type=\"inverted\">future</fermata>")
    let invalidSource = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(invalidXML.utf8))
    let invalid = try ruleVisualModel(xml: invalidXML, tick: 0)
    #expect(invalidSource.fermataEvents.first?.appearance?.shapeToken == "future")
    #expect(invalid.projection.marks.first { $0.kind == .fermata }?.fermataAppearance?.shape == nil)
    #expect(invalid.projection.fallbacks.contains { $0.kind == .mark && $0.sourceKindToken == "fermata" })
    #expect(try visualSnapshot(model: invalid, scrollTick: 0).hash == visualSnapshot(model: absent, scrollTick: 0).hash)
}

@MainActor
@Test
func notationCommonOrnamentsRetainWrittenIdentityAndVisibleInkWithoutChangingPlayback() throws {
    try compareNotationSourceRulePixels(trillVisualRuleProbe)
    let signs: [(String, UInt32)] = [
        ("trill-mark", 0xE566), ("mordent", 0xE56D), ("inverted-mordent", 0xE56C),
        ("turn", 0xE567), ("inverted-turn", 0xE568), ("turn slash=\"yes\"", 0xE569),
        ("vertical-turn", 0xE56A), ("inverted-vertical-turn", 0xE56B)
    ]
    func xml(sign: String, hidden: Bool = false) -> String {
        """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves>
        <clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        <barline location="left"><repeat direction="forward"/></barline>
        <note><pitch><step>C</step><octave>3</octave></pitch><duration>1</duration><voice>2</voice><type>quarter</type><staff>2</staff>
        <notations\(hidden ? " print-object=\"no\"" : "")><ornaments>\(sign)</ornaments></notations></note>
        <note><pitch><step>G</step><octave>3</octave></pitch><duration>3</duration><voice>2</voice><type>half</type><dot/><staff>2</staff></note>
        <barline location="right"><repeat direction="backward"/></barline></measure></part></score-partwise>
        """
    }
    let absent = try ruleVisualModel(xml: xml(sign: ""), tick: 0)
    let controls = try referenceSnapshots(absent)
    var hashes: [Int: Set<String>] = [:]
    for (element, expectedCode) in signs {
        for placement in ["above", "below"] {
            let sign = "<\(element) placement=\"\(placement)\"/>"
            let sourceXML = xml(sign: sign)
            let hiddenXML = xml(sign: sign, hidden: true)
            let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(sourceXML.utf8))
            let hidden = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(hiddenXML.utf8))
            let plan = makeTestScorePerformancePlan(from: source)
            let hiddenPlan = makeTestScorePerformancePlan(from: hidden)
            #expect(plan.noteEvents == hiddenPlan.noteEvents)
            #expect(plan.controllerEvents == hiddenPlan.controllerEvents)
            #expect(plan.tempoEvents == hiddenPlan.tempoEvents)
            let model = try ruleVisualModel(score: source, plan: plan, tick: 0)
            let hiddenModel = try ruleVisualModel(score: hidden, plan: hiddenPlan, tick: 0)
            let notation = try #require(model.projection.sourceNotes[0].performanceNotations.first)
            #expect(notation.sourceID?.sourceNoteID == source.notes[0].sourceID.map(MusicXMLCoreMapping.noteID))
            #expect(notation.style.placement == (placement == "above" ? .above : .below))
            #expect(model.projection.fallbacks.allSatisfy { $0.sourceNotationID != notation.sourceID })
            let layout = GrandStaffNotationLayoutService().makeLayout(prepared: model.prepared, context: model.context, viewportWidthStaffSpaces: 240, scrollTick: 0)
            let mark = try #require(layout.marks.first { mark in if case .ornament = mark.kind { true } else { false } })
            #expect(mark.glyphToken?.smuflCodePoint == expectedCode)
            #expect(mark.placement == (placement == "above" ? .above : .below))
            #expect(mark.staffNumber == 2 && mark.voice == 2)
            let item = try #require(layout.items.first { $0.tick == 0 })
            #expect(mark.minimumStaffStep == item.staffStep && mark.maximumStaffStep == item.staffStep)
            #expect(mark.id.hasPrefix(item.occurrenceID + ":ornament:"))
            for (width, control) in controls {
                let viewport = CGSize(width: CGFloat(width), height: 320)
                let visible = try visualSnapshot(model: model, scrollTick: 0, viewport: viewport, fullCanvas: true)
                let invisible = try visualSnapshot(model: hiddenModel, scrollTick: 0, viewport: viewport, fullCanvas: true)
                #expect(visible.hash != control.hash)
                #expect(invisible.hash == control.hash)
                let inserted = hashes[width, default: []].insert(visible.hash).inserted
                #expect(inserted, Comment(rawValue: "\(element), \(placement), \(width)"))
                print("NOTATION_ORNAMENT_PROBE|\(element)|\(placement)|\(width)|source=\(visible.hash)|control=\(control.hash)|hidden=\(invisible.hash)")
            }
        }
    }
    #expect(hashes.values.allSatisfy { $0.count == 16 })
    let written = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml(sign: "<trill-mark/><mordent/>").utf8))
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: written)
    let projection = try ScoreNotationProjection(sourceScore: written).associatingPerformance(
        plan: makeTestScorePerformancePlan(from: expanded), sourceScore: written, performedScore: expanded)
    let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection,
        measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 240, scrollTick: 0)
    let marks = layout.marks.filter { mark in if case .ornament = mark.kind { true } else { false } }
    #expect(marks.count == 4 && Set(marks.map(\.id)).count == 4)
    #expect(marks.map(\.tick) == [0, 0, ScoreTimebase.ticksPerQuarter * 4, ScoreTimebase.ticksPerQuarter * 4])
    let unsupported = try ruleVisualModel(xml: xml(sign: "<other-ornament smufl=\"ornamentUnknown\"/><other-ornament smufl=\"ornamentUnknownTwo\"/>"), tick: 0)
    #expect(unsupported.projection.fallbacks.filter { $0.reason == .unsupportedPerformanceNotation }.count == 2)
    #expect(try visualSnapshot(model: unsupported, scrollTick: 0).hash == visualSnapshot(model: absent, scrollTick: 0).hash)
}

@MainActor
@Test
func notationArticulationsAndPausesKeepTheirWrittenShapesAndVisibleInk() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = notationTestTemporaryDirectory.appending(path: "PianoNotationArticulations")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_ARTICULATION_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }
    let signs: [(String, String, String, UInt32, UInt32)] = [
        ("accent", "", "", 0xE4A0, 0xE4A1),
        ("strong-accent", " type=\"up\"", "", 0xE4AC, 0xE4AC),
        ("strong-accent", " type=\"down\"", "", 0xE4AD, 0xE4AD),
        ("staccato", "", "", 0xE4A2, 0xE4A3),
        ("tenuto", "", "", 0xE4A4, 0xE4A5),
        ("detached-legato", "", "", 0xE4B2, 0xE4B3),
        ("staccatissimo", "", "", 0xE4A6, 0xE4A7),
        ("spiccato", "", "", 0xE4AA, 0xE4AB),
        ("stress", "", "", 0xE4B6, 0xE4B7),
        ("unstress", "", "", 0xE4B8, 0xE4B9),
        ("soft-accent", "", "", 0xED40, 0xED41),
        ("breath-mark", "", "", 0xE4CE, 0xE4CE),
        ("breath-mark", "", "comma", 0xE4CE, 0xE4CE),
        ("breath-mark", "", "tick", 0xE4CF, 0xE4CF),
        ("breath-mark", "", "upbow", 0xE4D0, 0xE4D0),
        ("breath-mark", "", "salzedo", 0xE4D5, 0xE4D5),
        ("caesura", "", "", 0xE4D1, 0xE4D1),
        ("caesura", "", "normal", 0xE4D1, 0xE4D1),
        ("caesura", "", "thick", 0xE4D2, 0xE4D2),
        ("caesura", "", "short", 0xE4D3, 0xE4D3),
        ("caesura", "", "curved", 0xE4D4, 0xE4D4),
        ("caesura", "", "single", 0xF42C, 0xF42C)
    ]
    func xml(sign: String, hidden: Bool = false, rest: Bool = false, stem: String = "up") -> String {
        """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves>
        <clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        <note>\(rest ? "<rest/>" : "<pitch><step>G</step><octave>4</octave></pitch>")<duration>1</duration><voice>1</voice><type>quarter</type>\(rest ? "" : "<stem>\(stem)</stem>")<staff>1</staff>
        <notations\(hidden ? " print-object=\"no\"" : "")><articulations>\(sign)</articulations></notations></note>
        <note><pitch><step>E</step><octave>4</octave></pitch><duration>3</duration><voice>1</voice><type>half</type><dot/><staff>1</staff></note>
        </measure></part></score-partwise>
        """
    }
    let service = GrandStaffNotationLayoutService()
    for (rest, stem) in [(false, "up"), (false, "down"), (true, "none")] {
        let absent = try ruleVisualModel(xml: xml(sign: "", rest: rest, stem: stem), tick: 0)
        let controls = try referenceSnapshots(absent)
        var hashes: [Int: [String: String]] = [:]
        for (index, sign) in signs.enumerated() where !rest || index >= 11 {
            let (name, attributes, value, aboveCode, belowCode) = sign
            for placement in ["above", "below"] {
                let element = "<\(name)\(attributes) placement=\"\(placement)\">\(value)</\(name)>"
                let written = try ruleVisualModel(xml: xml(sign: element, rest: rest, stem: stem), tick: 0)
                let hidden = try ruleVisualModel(xml: xml(sign: element, hidden: true, rest: rest, stem: stem), tick: 0)
                let layout = service.makeLayout(prepared: written.prepared,
                    context: written.context, viewportWidthStaffSpaces: 240, scrollTick: 0)
                let mark = try #require(layout.marks.first { $0.articulationAppearance != nil })
                let expectedCode = placement == "above" ? aboveCode : belowCode
                #expect(mark.glyphToken?.smuflCodePoint == expectedCode)
                #expect(mark.placement == (placement == "above" ? .above : .below))
                #expect(mark.articulationAppearance?.sourceID?.sourceNoteID == written.projection.sourceNotes[0].id)
                #expect((mark.attachedRestID != nil) == rest)
                #expect((mark.rightOffsetStaffSpaces != nil) == (index >= 11))
                #expect(written.projection.fallbacks.isEmpty)
                if !rest, index == 10 {
                    let item = try #require(layout.items.first { $0.tick == 0 })
                    let chord = try #require(layout.chords.first { $0.id == item.chordID })
                    let metrics = GrandStaffEngravingMetrics()
                    let sameSide = (stem == "up" && placement == "above") || (stem == "down" && placement == "below")
                    let anchor = try #require(placement == "above" ? mark.maximumStaffStep : mark.minimumStaffStep)
                    if sameSide {
                        let distance = Double(abs(anchor - item.staffStep)) / 2 + metrics.markNoteGap
                        #expect(distance >= chord.tremoloStemLength(beamed: false, metrics: metrics)
                            + metrics.stemThickness / 2 + metrics.articulationStemClearance)
                    } else { #expect(anchor == item.staffStep) }
                }
                let key = "\(expectedCode)-\(placement)"
                for (width, control) in controls {
                    let viewport = CGSize(width: CGFloat(width), height: 320)
                    let prefix = "\(rest ? "rest" : "note")-\(stem)-\(index)-\(placement)"
                    let actual = try visualSnapshot(model: written, scrollTick: 0,
                        imageURL: width == 800 ? output?.appending(path: "\(prefix).png") : nil,
                        viewport: viewport, fullCanvas: true)
                    let invisible = try visualSnapshot(model: hidden, scrollTick: 0, viewport: viewport, fullCanvas: true)
                    #expect(actual.sampledInkPixelCount > 100 && actual.hash != control.hash)
                    #expect(invisible.hash == control.hash)
                    if let prior = hashes[width]?[key] { #expect(prior == actual.hash) }
                    else {
                        #expect(hashes[width]?.values.contains(actual.hash) != true)
                        hashes[width, default: [:]][key] = actual.hash
                    }
                    print("NOTATION_ARTICULATION_PROBE|rest=\(rest)|stem=\(stem)|index=\(index)|placement=\(placement)|width=\(width)|source=\(actual.hash)|control=\(control.hash)|hidden=\(invisible.hash)")
                }
            }
        }
    }
}

@MainActor
@Test
func notationRestDisplayPositionChangesVisibleInkWithoutSoundingPitch() throws {
    try compareNotationSourceRulePixels(restPositionVisualRuleProbe)
    let sourceXML = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time>
    <clef><sign>G</sign><line>2</line></clef></attributes>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>2</duration><type>half</type></note>
    <note><rest><display-step>A</display-step><display-octave>5</display-octave></rest><duration>2</duration><type>half</type><notations><fermata/></notations></note>
    </measure></part></score-partwise>
    """
    let controlXML = sourceXML.replacingOccurrences(of: "<rest><display-step>A</display-step><display-octave>5</display-octave></rest>", with: "<rest/>")
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(sourceXML.utf8))
    let control = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(controlXML.utf8))
    let sourcePlan = makeTestScorePerformancePlan(from: source)
    let controlPlan = makeTestScorePerformancePlan(from: control)
    #expect(sourcePlan.noteEvents == controlPlan.noteEvents)
    #expect(sourcePlan.tempoEvents == controlPlan.tempoEvents)
    #expect(sourcePlan.controllerEvents == controlPlan.controllerEvents)
    let tick = 2 * ScoreTimebase.ticksPerQuarter
    let sourceModel = try ruleVisualModel(xml: sourceXML, tick: tick)
    let controlModel = try ruleVisualModel(xml: controlXML, tick: tick)
    let layout = GrandStaffNotationLayoutService().makeLayout(prepared: sourceModel.prepared, context: sourceModel.context, viewportWidthStaffSpaces: 240,
        scrollTick: Double(tick))
    let rest = try #require(layout.rests.first)
    let fermata = try #require(layout.marks.first { $0.kind == .fermata })
    #expect(rest.staffStep == 10 && rest.glyphToken == .restHalfLegerLine)
    #expect(fermata.attachedRestID == rest.id && fermata.xPosition == rest.xPosition)
    #expect(fermata.maximumStaffStep == 10)
    for width in [480, 800, 1600] {
        let viewport = CGSize(width: CGFloat(width), height: 320)
        let actual = try visualSnapshot(model: sourceModel, scrollTick: Double(tick), viewport: viewport, fullCanvas: true)
        let expected = try visualSnapshot(model: controlModel, scrollTick: Double(tick), viewport: viewport, fullCanvas: true)
        #expect(actual.sampledInkPixelCount > 100 && expected.sampledInkPixelCount > 100)
        #expect(actual.hash != expected.hash)
        print("NOTATION_REST_POSITION_PROBE|\(width)|source=\(actual.hash)|control=\(expected.hash)")
    }
}

@MainActor
@Test
func notationGraceSlashUsesActualStemDirectionWithoutInventingDuration() throws {
    try compareNotationSourceRulePixels(graceSlashVisualRuleProbe)
    let sourceXML = try String(contentsOf: testFixtureURL("NotationFidelity/ReferenceScores/grace-notation.musicxml"), encoding: .utf8)
    let controlXML = sourceXML.replacingOccurrences(of: "slash=\"yes\"", with: "slash=\"no\"")
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(sourceXML.utf8))
    let control = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(controlXML.utf8))
    let sourcePlan = makeTestScorePerformancePlan(from: source)
    let controlPlan = makeTestScorePerformancePlan(from: control)
    #expect(sourcePlan.noteEvents.map(\.id) == controlPlan.noteEvents.map(\.id))
    #expect(sourcePlan.noteEvents.map(\.midiNote) == controlPlan.noteEvents.map(\.midiNote))
    #expect(sourcePlan.noteEvents.map(\.performedOnTick) == controlPlan.noteEvents.map(\.performedOnTick))
    #expect(sourcePlan.noteEvents.map(\.performedOffTick) == controlPlan.noteEvents.map(\.performedOffTick))
    #expect(sourcePlan.noteEvents.map(\.velocityResolution) == controlPlan.noteEvents.map(\.velocityResolution))
    let q = ScoreTimebase.ticksPerQuarter
    for (tick, code, beamed) in [(0, UInt32(0xE564), false), (q, 0xE565, false), (4*q, 0xE564, true), (6*q, 0xE565, true)] {
        let sourceModel = try ruleVisualModel(xml: sourceXML, tick: tick)
        let controlModel = try ruleVisualModel(xml: controlXML, tick: tick)
        let layout = GrandStaffNotationLayoutService().makeLayout(prepared: sourceModel.prepared, context: sourceModel.context, viewportWidthStaffSpaces: 240, scrollTick: Double(tick))
        let chord = try #require(layout.chords.first { $0.tick == tick && $0.graceSlashGlyphToken != nil })
        #expect(chord.graceSlashGlyphToken?.smuflCodePoint == code)
        #expect(layout.beams.contains { $0.chordIDs.contains(chord.id) } == beamed)
        for width in [480, 800, 1600] {
            let viewport = CGSize(width: CGFloat(width), height: 320)
            let actual = try visualSnapshot(model: sourceModel, scrollTick: Double(tick), viewport: viewport, fullCanvas: true)
            let expected = try visualSnapshot(model: controlModel, scrollTick: Double(tick), viewport: viewport, fullCanvas: true)
            #expect(actual.sampledInkPixelCount > 100 && expected.sampledInkPixelCount > 100)
            #expect(actual.hash != expected.hash)
            print("NOTATION_GRACE_SLASH_PROBE|\(tick)|\(code)|\(beamed)|\(width)|source=\(actual.hash)|control=\(expected.hash)")
        }
    }
}

private func verifyMeasuredMarkClearance(_ mark: GrandStaffNotationMark, in layout: GrandStaffNotationLayout) throws {
    let metrics = GrandStaffEngravingMetrics()
    let ink = try #require(mark.measuredInkBounds)
    let baseline = try #require(mark.measuredInkBaselineFromStaffBottom(metrics: metrics))
    let above = mark.placement == .above
    let nearEdge = baseline - (above ? ink.minY : ink.maxY)
    if let restID = mark.attachedRestID {
        let rest = try #require(layout.rests.first { $0.id == restID })
        let token = try #require(rest.glyphToken)
        let bounds = try #require(metrics.bounds(for: token))
        let edge = -Double(rest.staffStep) / 2 - (above ? bounds.maxY : bounds.minY) * metrics.glyphScale(size: rest.noteSize)
        #expect(above ? nearEdge <= edge - 0.24 : nearEdge >= edge + 0.24)
    }
    if let itemID = mark.attachedItemID,
       let item = layout.items.first(where: { $0.id == itemID }),
       let chord = layout.chords.first(where: { $0.id == item.chordID }),
       chord.stem.isVisible, chord.noteType.grandStaffHasStem,
       above == (chord.stem.direction == .up),
       let end = layout.items.first(where: { $0.id == chord.stem.endItemID }),
       end.staffNumber == item.staffNumber {
        let scale = metrics.glyphScale(size: chord.noteSize)
        let x = chord.stem.xOffset * metrics.noteheadColumnWidth * scale
        let halfStroke = metrics.stemThickness / 2
        if ink.minX <= x + halfStroke && ink.maxX >= x - halfStroke {
            let stemTip = -Double(end.staffStep) / 2 + (above ? -1 : 1) *
                chord.tremoloStemLength(beamed: false, metrics: metrics) * scale
            let gap = halfStroke + metrics.articulationStemClearance
            #expect(above ? nearEdge <= stemTip - gap + 1e-9 : nearEdge >= stemTip + gap - 1e-9)
        }
    }
}

@MainActor
@Test
func notationWrittenAccidentalMarksUseOwnedGlyphInkAndVisibility() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = notationTestTemporaryDirectory.appending(path: "PianoNotationAccidentalMarks")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_ACCIDENTAL_MARK_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }

    func xml(notations: String, rest: Bool = false, pitch: String = "G", octave: Int = 4) -> String {
        """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time>
        <staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        <note>\(rest ? "<rest/>" : "<pitch><step>\(pitch)</step><octave>\(octave)</octave></pitch>")<duration>1</duration><voice>1</voice><type>quarter</type>\(rest ? "" : "<stem>down</stem>")<staff>1</staff>\(notations)</note>
        <note><pitch><step>E</step><octave>4</octave></pitch><duration>3</duration><voice>1</voice><type>half</type><dot/><staff>1</staff></note>
        </measure></part></score-partwise>
        """
    }

    let service = GrandStaffNotationLayoutService()
    let metrics = GrandStaffEngravingMetrics()
    let kinds = ScoreAccidentalKind.allCases.filter { $0 != .unsupported }
    for attached in [false, true] {
        let empty = try ruleVisualModel(xml: xml(notations: ""), tick: 0)
        let base = try ruleVisualModel(xml: xml(notations: attached ? "<notations><ornaments><turn/></ornaments></notations>" : ""), tick: 0)
        let controls = try referenceSnapshots(base)
        let absentSnapshots = attached ? try referenceSnapshots(empty) : controls
        for placement in ["above", "below"] {
            var hashes: [Int: Set<String>] = [:]
            for kind in kinds {
                let element = "<accidental-mark placement=\"\(placement)\">\(kind.rawValue)</accidental-mark>"
                let body = attached ? "<ornaments><turn/>\(element)</ornaments>" : element
                let source = try ruleVisualModel(xml: xml(notations: "<notations>\(body)</notations>"), tick: 0)
                let hidden = try ruleVisualModel(xml: xml(notations: "<notations print-object=\"no\">\(body)</notations>"), tick: 0)
                let layout = service.makeLayout(prepared: source.prepared,
                    context: source.context, viewportWidthStaffSpaces: 240, scrollTick: 0)
                let mark = try #require(layout.marks.first { $0.measuredInkBounds != nil })
                try verifyMeasuredMarkClearance(mark, in: layout)
                let ink: GrandStaffAccidentalMarkInk
                if attached {
                    let group = try #require(mark.ornamentInk)
                    #expect(group.accidentals.count == 1)
                    ink = try #require(group.accidentals.first?.ink)
                    #expect(ink.appearance.attachment != .note)
                } else {
                    guard case let .accidentalMark(standalone) = mark.kind else {
                        Issue.record("Standalone accidental was not rendered independently")
                        continue
                    }
                    ink = standalone
                    #expect(ink.appearance.attachment == .note)
                }
                #expect(ink.glyphInk.glyphName == kind.glyphToken?.rawValue)
                #expect(ink.placement == (placement == "above" ? .above : .below))
                #expect(ink.appearance.sourceID?.sourceNoteID == source.projection.sourceNotes[0].id)
                #expect(source.projection.fallbacks.isEmpty)
                for ((width, control), (_, absent)) in zip(controls, absentSnapshots) {
                    let viewport = CGSize(width: CGFloat(width), height: 320)
                    let prefix = "\(attached ? "ornament" : "standalone")-\(kind.rawValue)-\(placement)"
                    let actual = try visualSnapshot(model: source, scrollTick: 0,
                        imageURL: width == 800 ? output?.appending(path: "\(prefix).png") : nil,
                        viewport: viewport, fullCanvas: true)
                    let invisible = try visualSnapshot(model: hidden, scrollTick: 0, viewport: viewport, fullCanvas: true)
                    #expect(actual.sampledInkPixelCount > 100 && actual.hash != control.hash)
                    #expect(invisible.hash == absent.hash)
                    #expect(hashes[width, default: []].insert(actual.hash).inserted,
                        Comment(rawValue: "Duplicate ink: \(prefix) / \(width)"))
                    print("NOTATION_ACCIDENTAL_MARK_PROBE|\(prefix)|width=\(width)|source=\(actual.hash)|control=\(control.hash)|hidden=\(invisible.hash)|absent=\(absent.hash)")
                }
            }
        }
    }

    // Enclosure and explicit size are independent from the pitch and owner.
    for rest in [false, true] {
        for attached in [false, true] {
            let empty = try ruleVisualModel(xml: xml(notations: "", rest: rest, octave: 6), tick: 0)
            let base = try ruleVisualModel(xml: xml(notations: attached ? "<notations><ornaments><turn placement=\"above\"/></ornaments></notations>" : "",
                rest: rest, octave: 6), tick: 0)
            let control = try visualSnapshot(model: base, scrollTick: 0, fullCanvas: true)
            let absent = attached ? try visualSnapshot(model: empty, scrollTick: 0, fullCanvas: true) : control
            var hashes: Set<String> = []
            for size in [ScoreNoteSize.full, .cue, .graceCue, .large] {
                for (parens, brackets) in [(false, false), (true, false), (false, true), (true, true)] {
                    let element = "<accidental-mark placement=\"above\" size=\"\(size.rawValue)\" parentheses=\"\(parens ? "yes" : "no")\" bracket=\"\(brackets ? "yes" : "no")\">sharp</accidental-mark>"
                    let body = attached ? "<ornaments><turn placement=\"above\"/>\(element)</ornaments>" : element
                    let source = try ruleVisualModel(xml: xml(notations: "<notations>\(body)</notations>", rest: rest, octave: 6), tick: 0)
                    let hidden = try ruleVisualModel(xml: xml(notations: "<notations print-object=\"no\">\(body)</notations>", rest: rest, octave: 6), tick: 0)
                    let layout = service.makeLayout(prepared: source.prepared,
                        context: source.context, viewportWidthStaffSpaces: 240, scrollTick: 0)
                    let mark = try #require(layout.marks.first { $0.measuredInkBounds != nil })
                    #expect((mark.attachedRestID != nil) == rest)
                    try verifyMeasuredMarkClearance(mark, in: layout)
                    let ink: GrandStaffAccidentalMarkInk
                    if attached { ink = try #require(mark.ornamentInk?.accidentals.first?.ink) }
                    else if case let .accidentalMark(standalone) = mark.kind { ink = standalone }
                    else { Issue.record("Missing standalone glyph"); continue }
                    #expect(ink.scale == metrics.glyphScale(size: size))
                    #expect(ink.glyphInk.enclosures.count == (parens ? 1 : 0) + (brackets ? 1 : 0))
                    let prefix = "style-\(rest)-\(attached)-\(size.rawValue)-\(parens)-\(brackets)"
                    let actual = try visualSnapshot(model: source, scrollTick: 0,
                        imageURL: output?.appending(path: "\(prefix).png"), fullCanvas: true)
                    let invisible = try visualSnapshot(model: hidden, scrollTick: 0, fullCanvas: true)
                    #expect(actual.hash != control.hash && invisible.hash == absent.hash)
                    #expect(hashes.insert(actual.hash).inserted)
                    print("NOTATION_ACCIDENTAL_MARK_PROBE|\(prefix)|width=800|source=\(actual.hash)|control=\(control.hash)|hidden=\(invisible.hash)|absent=\(absent.hash)")
                }
            }
        }
    }

    let fixture = try String(contentsOf: testFixtureURL("NotationFidelity/ReferenceScores/ornament-accidental-notation.musicxml"), encoding: .utf8)
    let fixtureModel = try ruleVisualModel(xml: fixture, tick: 0)
    let fixtureLayout = service.makeLayout(prepared: fixtureModel.prepared,
        context: fixtureModel.context, viewportWidthStaffSpaces: 240, scrollTick: 0)
    for mark in fixtureLayout.marks where mark.measuredInkBounds != nil {
        try verifyMeasuredMarkClearance(mark, in: fixtureLayout)
    }
    let below = fixtureLayout.marks.filter { $0.tick == 0 && $0.placement == .below && $0.measuredInkBounds != nil }
        .sorted { $0.collisionLevel < $1.collisionLevel }
    #expect(below.count == 2)
    if below.count == 2 {
        let a = below[0], b = below[1]
        let outer = try #require(a.measuredInkBaselineFromStaffBottom(metrics: metrics)) - (try #require(a.measuredInkBounds)).minY
        let inner = try #require(b.measuredInkBaselineFromStaffBottom(metrics: metrics)) - (try #require(b.measuredInkBounds)).maxY
        #expect(inner >= outer + 0.24)
    }
    for width in [480, 800, 1600] {
        let snapshot = try visualSnapshot(model: fixtureModel, scrollTick: 0,
            imageURL: output?.appending(path: "multiple-\(width).png"),
            viewport: CGSize(width: CGFloat(width), height: 320), fullCanvas: true)
        #expect(snapshot.sampledInkPixelCount > 100)
        print("NOTATION_ACCIDENTAL_MARK_FIXTURE|width=\(width)|\(snapshot.description)")
    }
}

@MainActor
@Test
func notationExtendedPointOrnamentsUseExactMeasuredGlyphsAndVisibility() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = notationTestTemporaryDirectory.appending(path: "PianoNotationExtendedPointOrnaments")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_EXTENDED_ORNAMENT_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }
    let signs: [(String, UInt32)] = [
        ("mordent long=\"yes\"", 0xE5BD),
        ("inverted-mordent long=\"yes\"", 0xE56E),
        ("shake", 0xE56E),
        ("haydn", 0xE56F),
        ("schleifer", 0xE587),
        ("other-ornament smufl=\"ornamentTrill\"", 0xE566),
        ("other-ornament smufl=\"ornamentTurn\"", 0xE567),
        ("other-ornament smufl=\"ornamentTurnInverted\"", 0xE568),
        ("other-ornament smufl=\"ornamentTurnSlash\"", 0xE569),
        ("other-ornament smufl=\"ornamentTurnUp\"", 0xE56A),
        ("other-ornament smufl=\"ornamentTurnUpS\"", 0xE56B),
        ("other-ornament smufl=\"ornamentShortTrill\"", 0xE56C),
        ("other-ornament smufl=\"ornamentMordent\"", 0xE56D),
        ("other-ornament smufl=\"ornamentTremblement\"", 0xE56E),
        ("other-ornament smufl=\"ornamentHaydn\"", 0xE56F),
        ("other-ornament smufl=\"ornamentShake3\"", 0xE582),
        ("other-ornament smufl=\"ornamentShakeMuffat1\"", 0xE584),
        ("other-ornament smufl=\"ornamentSchleifer\"", 0xE587),
        ("other-ornament smufl=\"ornamentPinceCouperin\"", 0xE588),
        ("other-ornament smufl=\"ornamentTremblementCouperin\"", 0xE589),
        ("other-ornament smufl=\"ornamentPrecompSlide\"", 0xE5B0),
        ("other-ornament smufl=\"ornamentPrecompDescendingSlide\"", 0xE5B1),
        ("other-ornament smufl=\"ornamentPrecompAppoggTrill\"", 0xE5B2),
        ("other-ornament smufl=\"ornamentPrecompAppoggTrillSuffix\"", 0xE5B3),
        ("other-ornament smufl=\"ornamentPrecompTurnTrillDAnglebert\"", 0xE5B4),
        ("other-ornament smufl=\"ornamentPrecompSlideTrillDAnglebert\"", 0xE5B5),
        ("other-ornament smufl=\"ornamentPrecompSlideTrillMarpurg\"", 0xE5B6),
        ("other-ornament smufl=\"ornamentPrecompTurnTrillBach\"", 0xE5B7),
        ("other-ornament smufl=\"ornamentPrecompSlideTrillBach\"", 0xE5B8),
        ("other-ornament smufl=\"ornamentPrecompSlideTrillMuffat\"", 0xE5B9),
        ("other-ornament smufl=\"ornamentPrecompSlideTrillSuffixMuffat\"", 0xE5BA),
        ("other-ornament smufl=\"ornamentPrecompTrillSuffixDandrieu\"", 0xE5BB),
        ("other-ornament smufl=\"ornamentPrecompPortDeVoixMordent\"", 0xE5BC),
        ("other-ornament smufl=\"ornamentPrecompTrillWithMordent\"", 0xE5BD),
        ("other-ornament smufl=\"ornamentPrecompCadence\"", 0xE5BE),
        ("other-ornament smufl=\"ornamentPrecompCadenceWithTurn\"", 0xE5BF),
        ("other-ornament smufl=\"ornamentPrecompDoubleCadenceLowerPrefix\"", 0xE5C0),
        ("other-ornament smufl=\"ornamentPrecompCadenceUpperPrefix\"", 0xE5C1),
        ("other-ornament smufl=\"ornamentPrecompCadenceUpperPrefixTurn\"", 0xE5C2),
        ("other-ornament smufl=\"ornamentPrecompDoubleCadenceUpperPrefix\"", 0xE5C3),
        ("other-ornament smufl=\"ornamentPrecompDoubleCadenceUpperPrefixTurn\"", 0xE5C4),
        ("other-ornament smufl=\"ornamentPrecompMordentRelease\"", 0xE5C5),
        ("other-ornament smufl=\"ornamentPrecompMordentUpperPrefix\"", 0xE5C6),
        ("other-ornament smufl=\"ornamentPrecompInvertedMordentUpperPrefix\"", 0xE5C7),
        ("other-ornament smufl=\"ornamentPrecompTrillLowerSuffix\"", 0xE5C8),
    ]
    func xml(sign: String, side: String, hidden: Bool = false) -> String {
        """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves>
        <clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        <note><pitch><step>G</step><octave>4</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><stem>\(side == "above" ? "up" : "down")</stem><staff>1</staff>
        <notations\(hidden ? " print-object=\"no\"" : "")><ornaments>\(sign)</ornaments></notations></note>
        <note><pitch><step>E</step><octave>4</octave></pitch><duration>3</duration><voice>1</voice><type>half</type><dot/><staff>1</staff></note>
        </measure></part></score-partwise>
        """
    }

    let service = GrandStaffNotationLayoutService()
    for placement in ["above", "below"] {
        let absent = try ruleVisualModel(xml: xml(sign: "", side: placement), tick: 0)
        let controls = try referenceSnapshots(absent)
        var hashes: [Int: [UInt32: String]] = [:]
        for (index, sign) in signs.enumerated() {
            let (element, expectedCode) = sign
            let body = "<\(element) placement=\"\(placement)\"/>"
            let sourceXML = xml(sign: body, side: placement)
            let hiddenXML = xml(sign: body, side: placement, hidden: true)
            let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(sourceXML.utf8))
            let hidden = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(hiddenXML.utf8))
            let plan = makeTestScorePerformancePlan(from: source)
            let hiddenPlan = makeTestScorePerformancePlan(from: hidden)
            #expect(plan.noteEvents == hiddenPlan.noteEvents)
            #expect(plan.tempoEvents == hiddenPlan.tempoEvents)
            #expect(plan.controllerEvents == hiddenPlan.controllerEvents)

            let model = try ruleVisualModel(score: source, plan: plan, tick: 0)
            let hiddenModel = try ruleVisualModel(score: hidden, plan: hiddenPlan, tick: 0)
            let notation = try #require(model.projection.sourceNotes[0].performanceNotations.first)
            #expect(notation.sourceID?.sourceNoteID == source.notes[0].sourceID.map(MusicXMLCoreMapping.noteID))
            #expect(notation.style.placement == (placement == "above" ? .above : .below))
            #expect(model.projection.fallbacks.allSatisfy { $0.sourceNotationID != notation.sourceID })
            let layout = service.makeLayout(prepared: model.prepared,
                context: model.context, viewportWidthStaffSpaces: 240, scrollTick: 0)
            let mark = try #require(layout.marks.first { if case .ornament = $0.kind { true } else { false } })
            #expect(mark.glyphToken?.smuflCodePoint == expectedCode)
            #expect(mark.placement == (placement == "above" ? .above : .below))
            #expect(mark.measuredInkBounds != nil)
            try verifyMeasuredMarkClearance(mark, in: layout)
            for (width, control) in controls {
                let viewport = CGSize(width: CGFloat(width), height: 320)
                let name = String(format: "%02d-%04X-%@", index, expectedCode, placement)
                let visible = try visualSnapshot(model: model, scrollTick: 0,
                    imageURL: width == 800 ? output?.appending(path: name + ".png") : nil,
                    viewport: viewport, fullCanvas: true)
                let invisible = try visualSnapshot(model: hiddenModel, scrollTick: 0, viewport: viewport, fullCanvas: true)
                #expect(visible.sampledInkPixelCount > 100 && visible.hash != control.hash)
                #expect(invisible.hash == control.hash)
                // Different XML declarations for the exact same named glyph keep identical ink.
                if let prior = hashes[width]?[expectedCode] {
                    #expect(prior == visible.hash)
                } else {
                    hashes[width, default: [:]][expectedCode] = visible.hash
                }
                print("NOTATION_EXTENDED_ORNAMENT_PROBE|\(name)|width=\(width)|source=\(visible.hash)|control=\(control.hash)|hidden=\(invisible.hash)")
            }
        }
        #expect(hashes.values.allSatisfy { $0.count == 40 })
        #expect(hashes.values.allSatisfy { Set($0.values).count == 40 })
    }
}

@MainActor
@Test
func notationCompoundOrnamentsPreserveEveryModifierAndDelayedPositionInActualInk() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = notationTestTemporaryDirectory.appending(path: "PianoNotationCompoundOrnaments")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_COMPOUND_ORNAMENT_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }
    var signs: [(element: String, delayed: Bool)] = []
    for token in ["mordent", "inverted-mordent"] {
        for long in ["no", "yes"] {
            for approach in [nil, "above", "below"] as [String?] {
                for departure in [nil, "above", "below"] as [String?] {
                    let prefix = approach.map { " approach=\"\($0)\"" } ?? ""
                    let suffix = departure.map { " departure=\"\($0)\"" } ?? ""
                    signs.append(("\(token) long=\"\(long)\"\(prefix)\(suffix)", false))
                }
            }
        }
    }
    for token in ["turn", "inverted-turn", "delayed-turn", "delayed-inverted-turn"] {
        for slash in ["no", "yes"] {
            signs.append(("\(token) slash=\"\(slash)\"", token.hasPrefix("delayed-")))
        }
    }
    #expect(signs.count == 44)
    func xml(sign: String, side: String, hidden: Bool = false) -> String {
        """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves>
        <clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        <note><pitch><step>G</step><octave>4</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><stem>\(side == "above" ? "up" : "down")</stem><staff>1</staff>
        <notations\(hidden ? " print-object=\"no\"" : "")><ornaments>\(sign)</ornaments></notations></note>
        <note><pitch><step>E</step><octave>4</octave></pitch><duration>3</duration><voice>1</voice><type>half</type><dot/><staff>1</staff></note>
        </measure></part></score-partwise>
        """
    }
    let service = GrandStaffNotationLayoutService()
    for placement in ["above", "below"] {
        let absent = try ruleVisualModel(xml: xml(sign: "", side: placement), tick: 0)
        let controls = try referenceSnapshots(absent)
        var hashes: [Int: Set<String>] = [:]
        for (index, sign) in signs.enumerated() {
            let body = "<\(sign.element) placement=\"\(placement)\"/>"
            let sourceXML = xml(sign: body, side: placement)
            let hiddenXML = xml(sign: body, side: placement, hidden: true)
            let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(sourceXML.utf8))
            let hidden = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(hiddenXML.utf8))
            let plan = makeTestScorePerformancePlan(from: source)
            let hiddenPlan = makeTestScorePerformancePlan(from: hidden)
            #expect(plan.noteEvents == hiddenPlan.noteEvents)
            #expect(plan.tempoEvents == hiddenPlan.tempoEvents)
            #expect(plan.controllerEvents == hiddenPlan.controllerEvents)
            let model = try ruleVisualModel(score: source, plan: plan, tick: 0)
            let hiddenModel = try ruleVisualModel(score: hidden, plan: hiddenPlan, tick: 0)
            #expect(model.projection.fallbacks.allSatisfy { $0.reason != .unsupportedPerformanceNotation })
            let layout = service.makeLayout(prepared: model.prepared,
                context: model.context, viewportWidthStaffSpaces: 240, scrollTick: 0)
            let mark = try #require(layout.marks.first { $0.ornamentInk != nil })
            let ink = try #require(mark.ornamentInk)
            let owner = try #require(layout.items.first { $0.id == mark.attachedItemID })
            let following = try #require(layout.items.first { $0.tick > owner.tick })
            #expect(ink.timing == (sign.delayed ? .delayed : .noteOnset))
            #expect(mark.tick == owner.tick + (sign.delayed ? owner.durationTicks / 2 : 0))
            if sign.delayed { #expect(mark.xPosition > owner.xPosition && mark.xPosition < following.xPosition) }
            else { #expect(mark.xPosition == owner.xPosition) }
            #expect(mark.placement == (placement == "above" ? .above : .below))
            try verifyMeasuredMarkClearance(mark, in: layout)
            for (width, control) in controls {
                let viewport = CGSize(width: CGFloat(width), height: 320)
                let name = String(format: "%02d-%@", index, placement)
                let visible = try visualSnapshot(model: model, scrollTick: 0,
                    imageURL: width == 800 ? output?.appending(path: name + ".png") : nil,
                    viewport: viewport, fullCanvas: true)
                let invisible = try visualSnapshot(model: hiddenModel, scrollTick: 0, viewport: viewport, fullCanvas: true)
                #expect(visible.sampledInkPixelCount > 100 && visible.hash != control.hash)
                #expect(invisible.hash == control.hash)
                #expect(hashes[width, default: []].insert(visible.hash).inserted)
                print("NOTATION_COMPOUND_ORNAMENT_PROBE|\(name)|width=\(width)|source=\(visible.hash)|control=\(control.hash)|hidden=\(invisible.hash)")
            }
        }
        #expect(hashes.values.allSatisfy { $0.count == 44 })
    }
}
