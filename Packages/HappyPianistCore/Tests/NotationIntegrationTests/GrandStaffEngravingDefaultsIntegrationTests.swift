import CoreGraphics
import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

private enum EngravingDefaultCase: String, CaseIterable, Sendable {
    case staff, stem, beam, leger, lightBarline, heavyBarline
    case bracket, dashes, enclosure, ending, octaveShift, pedal
    case slurMiddle, slurTip, tieMiddle, tieTip, tupletBracket, wedge
    case cueSize, graceSize, graceCueSize, largeSize, beamDistance
    case quarterRestGlyph, bassClefGlyph, wordFontSize, wordFontStyle

    var declaration: String {
        switch self {
        case .cueSize: "<appearance><note-size type=\"cue\">110</note-size></appearance>"
        case .graceSize: "<appearance><note-size type=\"grace\">105</note-size></appearance>"
        case .graceCueSize: "<appearance><note-size type=\"grace-cue\">95</note-size></appearance>"
        case .largeSize: "<appearance><note-size type=\"large\">180</note-size></appearance>"
        case .beamDistance: "<appearance><distance type=\"beam\">12</distance></appearance>"
        case .quarterRestGlyph: "<appearance><glyph type=\"quarter-rest\">restQuarterOld</glyph></appearance>"
        case .bassClefGlyph: "<appearance><glyph type=\"f-clef\">fClefFrench</glyph></appearance>"
        case .wordFontSize: "<word-font font-size=\"18\"/>"
        case .wordFontStyle: "<word-font font-family=\"Menlo\" font-style=\"italic\" font-weight=\"bold\"/>"
        default: "<appearance><line-width type=\"\(lineType)\">8</line-width></appearance>"
        }
    }

    var lineRole: ScoreEngravingDefaults.LineRole? {
        switch self {
        case .staff: .staff; case .stem: .stem; case .beam: .beam; case .leger: .ledger
        case .lightBarline: .lightBarline; case .heavyBarline: .heavyBarline
        case .bracket: .bracket; case .dashes: .dashes; case .enclosure: .enclosure; case .ending: .ending
        case .octaveShift: .octaveShift; case .pedal: .pedal
        case .slurMiddle: .slurMiddle; case .slurTip: .slurTip; case .tieMiddle: .tieMiddle; case .tieTip: .tieTip
        case .tupletBracket: .tupletBracket; case .wedge: .wedge
        default: nil
        }
    }

    var lineType: String {
        switch self {
        case .lightBarline: "light barline"
        case .heavyBarline: "heavy barline"
        case .octaveShift: "octave shift"
        case .slurMiddle: "slur middle"
        case .slurTip: "slur tip"
        case .tieMiddle: "tie middle"
        case .tieTip: "tie tip"
        case .tupletBracket: "tuplet bracket"
        default: rawValue
        }
    }
}

private func engravingDefaultsXML(_ declaration: String, timewise: Bool) -> String {
    let header = "<defaults><scaling><millimeters>7</millimeters><tenths>40</tenths></scaling>\(declaration)</defaults><part-list><score-part id=\"P1\"><part-name print-object=\"no\">Piano</part-name></score-part></part-list>"
    let measures = [
        """
        <attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        <barline location="left"><bar-style>regular</bar-style><ending number="1" type="start">1.</ending></barline>
        <direction placement="above"><direction-type><words enclosure="rectangle" color="#FF0000">dolce</words></direction-type><staff>1</staff></direction>
        <direction placement="above"><direction-type><bracket type="start" number="1" line-end="up" color="#FF0000"/></direction-type><staff>1</staff></direction>
        <direction placement="above"><direction-type><dashes type="start" number="2" color="#FF0000"/></direction-type><staff>1</staff></direction>
        <direction placement="above"><direction-type><octave-shift type="down" number="3" size="8" color="#FF0000"/></direction-type><staff>1</staff></direction>
        <direction placement="below"><direction-type><wedge type="crescendo" number="4" color="#FF0000"/></direction-type><staff>1</staff></direction>
        <direction placement="below"><direction-type><pedal type="start" number="5" line="yes" sign="no" color="#FF0000"/></direction-type><staff>2</staff></direction>
        <note color="#FF0000"><grace/><pitch><step>C</step><octave>5</octave></pitch><voice>1</voice><type>eighth</type><staff>1</staff></note>
        <note color="#FF0000"><grace/><cue/><pitch><step>D</step><octave>5</octave></pitch><voice>1</voice><type>eighth</type><staff>1</staff></note>
        <note color="#FF0000"><pitch><step>C</step><octave>6</octave></pitch><duration>1</duration><voice>1</voice><type>16th</type><stem color="#FF0000">down</stem><staff>1</staff><beam number="1" color="#FF0000">begin</beam><beam number="2" color="#FF0000">begin</beam><notations><tuplet type="start" number="1" bracket="yes"/></notations></note>
        <note color="#FF0000"><pitch><step>D</step><octave>6</octave></pitch><duration>1</duration><voice>1</voice><type>16th</type><stem color="#FF0000">down</stem><staff>1</staff><beam number="1">end</beam><beam number="2">end</beam><notations><tuplet type="stop" number="1"/></notations></note>
        <note color="#FF0000"><pitch><step>E</step><octave>5</octave></pitch><duration>4</duration><tie type="start"/><voice>1</voice><type size="large">quarter</type><staff>1</staff><notations><tied type="start" color="#FF0000"/><slur type="start" number="1" color="#FF0000"/></notations></note>
        <note color="#FF0000"><pitch><step>E</step><octave>5</octave></pitch><duration>4</duration><tie type="stop"/><voice>1</voice><type>quarter</type><staff>1</staff><notations><tied type="stop"/><slur type="stop" number="1"/></notations></note>
        <direction placement="above"><direction-type><bracket type="stop" number="1" line-end="up"/></direction-type><staff>1</staff></direction>
        <direction placement="above"><direction-type><dashes type="stop" number="2"/></direction-type><staff>1</staff></direction>
        <direction placement="above"><direction-type><octave-shift type="stop" number="3" size="8"/></direction-type><staff>1</staff></direction>
        <direction placement="below"><direction-type><wedge type="stop" number="4"/></direction-type><staff>1</staff></direction>
        <direction placement="below"><direction-type><pedal type="stop" number="5" line="yes" sign="no"/></direction-type><staff>2</staff></direction>
        <note color="#FF0000"><rest/><duration>4</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>
        <note color="#FF0000"><cue/><pitch><step>F</step><octave>5</octave></pitch><duration>2</duration><voice>1</voice><type>eighth</type><staff>1</staff></note>
        <barline location="right"><bar-style>light-heavy</bar-style><ending number="1" type="stop"/></barline>
        """,
        """
        <note><pitch><step>C</step><octave>3</octave></pitch><duration>16</duration><voice>2</voice><type>whole</type><staff>2</staff></note>
        <barline location="right"><bar-style>regular</bar-style></barline>
        """
    ]
    let root = timewise ? "score-timewise" : "score-partwise"
    let body = measures.enumerated().map { index, measure in
        "<measure number=\"\(index + 1)\">" + (timewise ? "<part id=\"P1\">\(measure)</part>" : measure) + "</measure>"
    }.joined()
    return "<\(root) version=\"4.0\">\(header)" + (timewise ? body : "<part id=\"P1\">\(body)</part>") + "</\(root)>"
}

@MainActor
@Test(arguments: EngravingDefaultCase.allCases, [false, true])
private func scoreWideEngravingDefaultsReachNativeInkWithoutChangingPerformance(
    variant: EngravingDefaultCase, timewise: Bool
) async throws {
    func snapshot(_ declaration: String) async throws -> (ScorePerformancePlan, NotationRasterInk, [Data], GrandStaffNotationPresentation, MusicXMLScore) {
        let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(engravingDefaultsXML(declaration, timewise: timewise).utf8))
        let plan = makeTestScorePerformancePlan(from: source)
        let projection = try ScoreNotationProjection(sourceScore: source)
            .associatingPerformance(plan: plan, sourceScore: source, performedScore: source)
        let service = GrandStaffNotationLayoutService()
        let prepared = service.prepare(input: .init(projection: projection, measureSpans: source.measures.map(MusicXMLCoreMapping.measure)))
        let timeline = try MusicXMLCoreMapping.attributeTimeline(source)
        let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
            size: .init(width: 1800, height: 900), lineSpacing: 16,
            prepared: prepared, overlay: .empty,
            context: .init(attributeTimeline: timeline, atTick: 0), focusedHand: nil, scrollTick: 0)
        let raster = try notationRasterInk(presentation)
        let pages = try await GrandStaffScorePaperRenderer.openingPages(projection: projection,
            measureSpans: source.measures.map(MusicXMLCoreMapping.measure), attributeTimeline: timeline, title: "Appearance",
            composer: "", size: .init(width: 1100, height: 1500), maximumPages: 1)
        let paper = try pages.map { image in
            try #require(image.dataProvider?.data) as Data
        }
        #expect(presentation.viewportLayout.engravingMetrics.defaults == projection.printLayout.engraving)
        return (plan, raster, paper, presentation, source)
    }
    let plain = try await snapshot("")
    let styled = try await snapshot(variant.declaration)
    #expect(plain.0.noteEvents == styled.0.noteEvents)
    #expect(plain.1.red > 0)
    #expect(!plain.2.isEmpty && plain.2.count == styled.2.count)
    #expect(plain.1.hash != styled.1.hash, "Rolling notation must consume score-wide defaults")
    #expect(plain.2 != styled.2, "Paper notation must consume the same defaults")
    let metrics = styled.3.viewportLayout.engravingMetrics
    let notation = styled.3.notationLayout
    let nativeWordFont = styled.4.resolvedPrintLayout(primaryPartID: "P1").defaults.engraving.wordFont
    switch variant {
    case .cueSize, .graceSize, .graceCueSize, .largeSize:
        let (size, ratio): (ScoreNoteSize, Double) = switch variant {
        case .cueSize: (.cue, 1.1)
        case .graceSize: (.grace, 1.05)
        case .graceCueSize: (.graceCue, 0.95)
        default: (.large, 1.8)
        }
        #expect(metrics.glyphScale(size: size) == ratio)
        #expect(notation.items.contains { $0.noteSize == size })
        #expect(metrics.glyphScale(size: .full) == 1)
    case .beamDistance:
        #expect(metrics.beamSpacing == metrics.beamThickness + 1.2)
        #expect(!notation.beams.isEmpty)
    case .quarterRestGlyph:
        #expect(metrics.glyph(for: .restQuarter) == .restQuarterOld)
        #expect(metrics.bounds(for: .restQuarter) == metrics.bounds(for: .restQuarterOld))
        #expect(metrics.bounds(for: .restQuarter) != plain.3.viewportLayout.engravingMetrics.bounds(for: .restQuarter))
    case .bassClefGlyph:
        #expect(metrics.glyph(for: .fClef) == .fClefFrench)
        #expect(styled.3.viewportLayout.header.clefs[2]?.glyph == .fClefFrench)
    case .wordFontSize:
        #expect(nativeWordFont.sourceAttributes.sourceValue(for: "font-size") == "18")
        #expect(metrics.wordAttributes(.init()) == MusicXMLCoreMapping.style(nativeWordFont))
        #expect(metrics.wordAttributes(.init(fontSize: .points(9))).fontSize == .points(9))
    case .wordFontStyle:
        #expect(nativeWordFont.sourceAttributes == MusicXMLOpaqueAttributes(["font-family": "Menlo", "font-style": "italic", "font-weight": "bold"]))
        #expect(metrics.wordAttributes(.init()) == MusicXMLCoreMapping.style(nativeWordFont))
        #expect(metrics.wordAttributes(.init(fontStyle: .normal)).fontStyle == .normal)
    default:
        let role = try #require(variant.lineRole)
        #expect(metrics.defaults.lineWidths[role] == 0.8)
        #expect(metrics.lineWidth(role, fallback: 0.1) == 0.8)
        switch variant {
        case .staff: #expect(metrics.staffLineThickness == 0.8)
        case .stem: #expect(metrics.stemThickness == 0.8)
        case .beam: #expect(metrics.beamThickness == 0.8)
        case .leger: #expect(metrics.ledgerLineThickness == 0.8)
        case .wedge: #expect(metrics.hairpinThickness == 0.8)
        case .bracket, .dashes, .octaveShift, .pedal:
            #expect(notation.directionLines.contains { $0.lineWidth == 0.8 })
        case .ending: #expect(notation.endings.contains { $0.lineWidth == 0.8 })
        default: break
        }
    }
}

private enum OctaveAppearanceCase: String, CaseIterable, Sendable {
    case up8, down8, up15, down15, up22, down22

    var direction: String { rawValue.hasPrefix("up") ? "up" : "down" }
    var size: Int { Int(rawValue.filter(\.isNumber))! }
    var staff: Int { direction == "up" ? 2 : 1 }
    var canonical: String {
        switch self {
        case .up8: "ottavaBassaVb"
        case .down8: "ottavaAlta"
        case .up15: "quindicesimaBassaMb"
        case .down15: "quindicesimaAlta"
        case .up22: "ventiduesimaBassaMb"
        case .down22: "ventiduesimaAlta"
        }
    }
    var neutral: String {
        switch size {
        case 8: "ottava"
        case 15: "quindicesima"
        default: "ventiduesima"
        }
    }

    func xml(styled: Bool, timewise: Bool) -> String {
        let defaults = styled ? """
            <defaults><appearance><glyph type="octave-shift-\(direction)-\(size)">\(neutral)</glyph>
            <glyph type="octave-shift-continue-\(size)">\(canonical)</glyph></appearance></defaults>
            """ : ""
        let header = defaults + "<part-list><score-part id=\"P1\"><part-name print-object=\"no\">Piano</part-name></score-part></part-list>"
        let octave = direction == "up" ? 2 : 6
        func notes(_ step: String) -> String {
            """
            <note><pitch><step>\(step)</step><octave>\(octave)</octave></pitch><duration>4</duration><voice>1</voice><type>quarter</type><staff>\(staff)</staff></note>
            <note><pitch><step>\(step)</step><octave>\(octave)</octave></pitch><duration>4</duration><voice>1</voice><type>quarter</type><staff>\(staff)</staff></note>
            """
        }
        func mark(_ type: String, id: String) -> String {
            """
            <direction><direction-type><octave-shift type="\(type)" number="3" size="\(size)" id="\(id)" color="#FF0000"/></direction-type><staff>\(staff)</staff></direction>
            """
        }
        let measures = [
            """
            <attributes><divisions>4</divisions><time><beats>2</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
            <barline location="left"><repeat direction="forward"/></barline>
            \(mark(direction, id: "octave-start"))
            \(notes("C"))
            """,
            """
            <print new-system="yes"/>
            \(mark("continue", id: "octave-continuation"))
            <direction placement="above"><direction-type><symbol id="literal-symbol" color="#0000FF">\(canonical)</symbol></direction-type><staff>\(staff == 1 ? 2 : 1)</staff></direction>
            \(notes("D"))
            """,
            """
            \(notes("E"))
            \(mark("stop", id: "octave-stop"))
            <barline location="right"><repeat direction="backward"/></barline>
            """
        ]
        let root = timewise ? "score-timewise" : "score-partwise"
        let body = measures.enumerated().map { index, value in
            "<measure number=\"\(index + 1)\">" + (timewise ? "<part id=\"P1\">\(value)</part>" : value) + "</measure>"
        }.joined()
        return "<\(root) version=\"4.0\">\(header)" + (timewise ? body : "<part id=\"P1\">\(body)</part>") + "</\(root)>"
    }
}

@MainActor
@Test(arguments: OctaveAppearanceCase.allCases, [false, true])
private func writtenOctaveGlyphsRetainExplicitSymbolIdentityAndContinuation(
    variant: OctaveAppearanceCase, timewise: Bool
) async throws {
    let sources = try [false, true].map {
        try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(variant.xml(styled: $0, timewise: timewise).utf8))
    }
    var plans: [ScorePerformancePlan] = []
    var literalPaths: [GrandStaffPointInk] = []
    var rasterHashes: [String] = []
    var paperData: [[Data]] = []
    for (index, source) in sources.enumerated() {
        let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
        let plan = makeTestScorePerformancePlan(from: expanded)
        plans.append(plan)
        let projection = try ScoreNotationProjection(sourceScore: source)
            .associatingPerformance(plan: plan, sourceScore: source, performedScore: expanded)
        #expect(projection.directionLinePairing.sourceSpans.count == 1)
        #expect(projection.directionLinePairing.performedSpans.count == 2)
        let metrics = GrandStaffEngravingMetrics(defaults: projection.printLayout.engraving)
        func marks(_ id: String) -> [ScoreNotationProjection.Mark] {
            let nativeIDs = Set(expanded.writtenDirections.filter {
                $0.content.style.sourceAttributes.sourceValue(for: "id") == id
            }.map(\.id))
            return projection.marks.filter { nativeIDs.contains($0.id) }
        }
        func ink(_ id: String) throws -> [GrandStaffPointInk] {
            try marks(id).compactMap(\.writtenPoint).map {
                try #require(GrandStaffPointInk.make(source: $0, kind: .symbol, metrics: metrics))
            }
        }
        let starts = try ink("octave-start")
        let continuations = try ink("octave-continuation")
        let literals = try ink("literal-symbol")
        #expect(starts.count == 2 && continuations.count == 2 && literals.count == 2)
        let expectedNames = index == 0 ? [variant.canonical, variant.neutral] : [variant.neutral, variant.canonical]
        for (actual, expected) in [(starts, expectedNames[0]), (continuations, expectedNames[1])] {
            for point in actual {
                let reference = ScoreWrittenPointMark(owner: point.source.owner,
                    sourceElementOrdinal: point.source.sourceElementOrdinal,
                    horizontalOriginTick: point.source.horizontalOriginTick,
                    style: point.source.style, runs: [.symbol(expected)])
                let expectedInk = try #require(GrandStaffPointInk.make(source: reference, kind: .symbol))
                #expect(point.path == expectedInk.path)
            }
        }
        literalPaths.append(try #require(literals.first))
        let continuationMarks = marks("octave-continuation")
        #expect(continuationMarks.count == 2)
        #expect(continuationMarks.allSatisfy { $0.placement == (variant.direction == "up" ? .below : .above) })
        let prepared = GrandStaffNotationLayoutService().prepare(input: .init(projection: projection, measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure)))
        let lines = prepared.directionLines.filter { $0.startEndpoint.family == .octaveShift }
        #expect(lines.count == 4)
        for index in stride(from: 0, to: lines.count - 1, by: 2) {
            let preceding = try #require(lines[index].body)
            let following = try #require(lines[index + 1].body)
            if let continuation = continuations.first {
                #expect(following.start.x - preceding.end.x >= continuation.bounds.width + 0.49)
            }
        }
        let timeline = try MusicXMLCoreMapping.attributeTimeline(expanded)
        let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
            size: .init(width: 1800, height: 900), lineSpacing: 16, prepared: prepared, overlay: .empty,
            context: .init(attributeTimeline: timeline, atTick: 0), focusedHand: nil,
            scrollTick: Double(ScoreTimebase.ticksPerQuarter * 2))
        rasterHashes.append(try notationRasterInk(presentation).hash)
        let writtenPlan = makeTestScorePerformancePlan(from: source)
        let writtenProjection = try ScoreNotationProjection(sourceScore: source)
            .associatingPerformance(plan: writtenPlan, sourceScore: source, performedScore: source)
        let writtenTimeline = try MusicXMLCoreMapping.attributeTimeline(source)
        let pages = try await GrandStaffScorePaperRenderer.openingPages(projection: writtenProjection,
            measureSpans: source.measures.map(MusicXMLCoreMapping.measure), attributeTimeline: writtenTimeline, title: "Octaves",
            composer: "", size: .init(width: 1100, height: 1500), maximumPages: 2)
        paperData.append(try pages.map { try #require($0.dataProvider?.data) as Data })
    }
    #expect(plans[0].noteEvents == plans[1].noteEvents)
    #expect(literalPaths[0].path == literalPaths[1].path, "A named symbol is not a context-specific default")
    #expect(rasterHashes[0] != rasterHashes[1])
    #expect(!paperData[0].isEmpty && paperData[0].count == paperData[1].count && paperData[0] != paperData[1])
}


@Test(arguments: [false, true])
func clefDefaultsPreserveWrittenOctaveAndRejectUnrelatedAlternates(timewise: Bool) throws {
    let variants: [(sign: String, line: Int, shift: Int, family: String, name: String, expected: GrandStaffGlyphToken)] = [
        ("F", 4, -1, "f-clef", "fClefFrench", .fClefFrench),
        ("F", 4, 1, "f-clef", "fClef19thCentury", .fClef19thCentury),
        ("F", 4, 2, "f-clef", "fClefSmall", .fClefSmall),
        ("C", 3, -1, "c-clef", "cClefFrench", .cClefFrench),
        ("C", 3, 0, "c-clef", "cClefSquare", .cClefSquare),
        ("C", 3, 1, "c-clef", "cClefSmall", .cClefSmall),
        ("C", 3, 2, "c-clef", "cClefFrench20C", .cClefFrench20C),
        ("G", 2, -1, "g-clef-ottava-bassa", "gClef8vbOld", .gClef8vbOld),
        ("G", 2, -1, "g-clef-ottava-bassa", "gClef8vbCClef", .gClef8vbCClef),
        ("G", 2, -1, "g-clef-ottava-bassa", "gClef8vbFrench", .gClef8vb),
        ("F", 4, 0, "f-clef", "restQuarterOld", .fClef)
    ]
    for variant in variants {
        let declaration = "<appearance><glyph type=\"\(variant.family)\">\(variant.name)</glyph></appearance>"
        let xml = engravingDefaultsXML(declaration, timewise: timewise).replacingOccurrences(
            of: "<clef number=\"2\"><sign>F</sign><line>4</line></clef>",
            with: "<clef number=\"2\"><sign>\(variant.sign)</sign><line>\(variant.line)</line><clef-octave-change>\(variant.shift)</clef-octave-change></clef>")
        let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        let projection = try ScoreNotationProjection(sourceScore: source)
            .associatingPerformance(plan: makeTestScorePerformancePlan(from: source), sourceScore: source, performedScore: source)
        let timeline = try MusicXMLCoreMapping.attributeTimeline(source)
        let context = GrandStaffNotationContext(attributeTimeline: timeline, atTick: 0)
        let metrics = GrandStaffEngravingMetrics(defaults: projection.printLayout.engraving)
        let clef = try #require(context.headerClef(staffNumber: 2, metrics: metrics))
        #expect(clef.glyph == variant.expected, "\(variant.family) / \(variant.name)")
        #expect(clef.staffStep == (variant.line - 1) * 2)
        #expect(clef.source.octaveChange == variant.shift)
        #expect(!clef.ink.path.isEmpty)
        if variant.sign != "G", variant.shift != 0, variant.expected.rawValue != "fClef" {
            let unshifted = GrandStaffClefInk.make(glyph: variant.expected.glyph,
                signToken: variant.sign, octaveChange: 0)
            #expect(clef.ink.path != unshifted.path, "A style change must not remove the octave numeral")
            #expect(clef.ink.bounds.height > unshifted.bounds.height)
        }
    }
}
