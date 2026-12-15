import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import SwiftUI
import Testing

@MainActor
@Test(arguments: [("common", 4, 4), ("cut", 2, 2), ("single-number", 3, 4), ("note", 3, 8), ("dotted-note", 6, 8)])
func writtenMeterSymbolChangesBothHeaderAndInlineInk(symbol: String, beats: Int, beatType: Int) throws {
    try PianoNotationFont.register()
    let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>"
    func score(_ token: String) throws -> MusicXMLScore {
        let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">
        <measure number="1"><attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>\(note)</measure>
        <measure number="2"><attributes><time symbol="\(token)"><beats>\(beats)</beats><beat-type>\(beatType)</beat-type></time></attributes>\(note)</measure>
        <measure number="3">\(note)</measure></part></score-partwise>
        """
        return try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    }
    let written = try score(symbol)
    let normal = try score("normal")
    let tick = ScoreTimebase.ticksPerQuarter
    let writtenTimeline = try MusicXMLCoreMapping.attributeTimeline(written)
    let normalTimeline = try MusicXMLCoreMapping.attributeTimeline(normal)
    let nativeMeter = try #require(written.timeSignature(atTick: tick)?.meter)
    #expect(nativeMeter.symbolToken == symbol)
    #expect(writtenTimeline.meter(atTick: tick) == MusicXMLCoreMapping.meter(nativeMeter))
    #expect(writtenTimeline.meter(atTick: tick)?.components == normalTimeline.meter(atTick: tick)?.components)
    let plan = makeTestScorePerformancePlan(from: normal)
    let writtenProjection = try ScoreNotationProjection(sourceScore: written)
        .associatingPerformance(plan: plan, sourceScore: written, performedScore: written)
    let normalProjection = try ScoreNotationProjection(sourceScore: normal)
        .associatingPerformance(plan: plan, sourceScore: normal, performedScore: normal)
    #expect(writtenProjection.performedOccurrences == normalProjection.performedOccurrences)
    let model = GrandStaffNotationPresentationViewModel()
    let writtenContext = GrandStaffNotationContext(attributeTimeline: writtenTimeline, atTick: tick)
    let normalContext = GrandStaffNotationContext(attributeTimeline: normalTimeline, atTick: tick)
    let initialContext = GrandStaffNotationContext(attributeTimeline: normalTimeline, atTick: 0)
    for width in [480, 800, 1600] {
        for theme in [ColorScheme.light, .dark] {
            func ink(_ projection: ScoreNotationProjection, _ context: GrandStaffNotationContext) throws -> String {
                let presentation = model.makePresentation(size: CGSize(width: width, height: 320),
                    lineSpacing: 14, projection: projection, overlay: .empty, measureSpans: normal.measures.map(MusicXMLCoreMapping.measure),
                    context: context, focusedHand: nil, scrollTick: Double(tick))
                return try notationRasterInk(presentation, colorScheme: theme).hash
            }
            let header = try ink(normalProjection, writtenContext)
            let numericHeader = try ink(normalProjection, normalContext)
            let inline = try ink(writtenProjection, initialContext)
            let numericInline = try ink(normalProjection, initialContext)
            #expect(header != numericHeader, "\(symbol) header must preserve its written form")
            #expect(inline != numericInline, "\(symbol) inline must preserve its written form")
            print("NOTATION_METER_SYMBOL|\(symbol)|\(width)|\(theme)|\(header)|\(numericHeader)|\(inline)|\(numericInline)")
        }
    }
}

@MainActor
@Test
func additiveCompositeAndStaffSpecificMetersKeepTheirMeasuredInkAndScope() throws {
    try PianoNotationFont.register()
    let q = ScoreTimebase.ticksPerQuarter
    let normal = "<time><beats>5</beats><beat-type>8</beat-type></time>"
    let additive = "<time><beats>3+2</beats><beat-type>8</beat-type></time>"
    let composite = "<time><beats>3</beats><beat-type>8</beat-type><beats>2</beats><beat-type>8</beat-type></time>"
    let lower = "<time number=\"2\" symbol=\"cut\"><beats>2</beats><beat-type>2</beat-type></time>"
    func score(_ time: String) throws -> MusicXMLScore {
        let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>"
        let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">
        <measure number="1"><attributes><divisions>4</divisions>\(normal)<staves>2</staves></attributes>\(note)</measure>
        <measure number="2"><attributes>\(time)</attributes>\(note)</measure><measure number="3">\(note)</measure></part></score-partwise>
        """
        return try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    }
    let scores = try [normal, additive, composite, normal + lower].map(score)
    let plan = makeTestScorePerformancePlan(from: scores[0])
    let projections = try scores.map { try ScoreNotationProjection(sourceScore: $0)
        .associatingPerformance(plan: plan, sourceScore: $0, performedScore: $0) }
    #expect(projections.allSatisfy { $0.performedOccurrences == projections[0].performedOccurrences })
    let timelines = try scores.map { try MusicXMLCoreMapping.attributeTimeline($0) }
    let contexts = timelines.map { GrandStaffNotationContext(attributeTimeline: $0, atTick: q) }
    #expect(contexts[1].meters[1]?.components == [.init(beatGroups: [3, 2], beatType: 8)])
    #expect(contexts[2].meters[1]?.components == [.init(beatGroups: [3], beatType: 8), .init(beatGroups: [2], beatType: 8)])
    #expect(contexts[3].meters[1]?.displayText == "5/8")
    let lowerMeter = try #require(scores[3].timeSignature(atTick: q, partID: "P1", staffNumber: 2)?.meter)
    #expect(lowerMeter.symbolToken == "cut")
    #expect(contexts[3].meters[2] == MusicXMLCoreMapping.meter(lowerMeter))
    #expect(contexts[3].meters[2]?.symbol == .cut)
    #expect(projections[3].attributeChanges.first { $0.staff == 1 && $0.tick == q }?.meter?.displayText == "5/8")
    #expect(projections[3].attributeChanges.first { $0.staff == 2 && $0.tick == q }?.meter?.symbol == .cut)
    let model = GrandStaffNotationPresentationViewModel()
    let initialContext = GrandStaffNotationContext(attributeTimeline: timelines[0], atTick: 0)
    for width in [480, 800, 1600] {
        for theme in [ColorScheme.light, .dark] {
            func render(_ projection: ScoreNotationProjection, _ context: GrandStaffNotationContext) throws -> String {
                let presentation = model.makePresentation(size: CGSize(width: width, height: 320),
                    lineSpacing: 14, projection: projection, overlay: .empty, measureSpans: scores[0].measures.map(MusicXMLCoreMapping.measure),
                    context: context, focusedHand: nil, scrollTick: Double(q))
                return try notationRasterInk(presentation, colorScheme: theme).hash
            }
            let headers = try contexts.map { try render(projections[0], $0) }
            let inline = try projections.map { try render($0, initialContext) }
            #expect(Set(headers).count == scores.count)
            #expect(Set(inline).count == scores.count)
            print("NOTATION_METER_GROUPS|\(width)|\(theme)|\(headers.joined(separator: "|"))|\(inline.joined(separator: "|"))")
        }
    }
}

@MainActor
@Test
func hiddenUnmeasuredAndInterchangeableMetersPreserveRhythmAndWrittenInk() throws {
    try PianoNotationFont.register()
    let q = ScoreTimebase.ticksPerQuarter
    let fraction = "<beats>3</beats><beat-type>4</beat-type>"
    let alternate = "<beats>6</beats><beat-type>8</beat-type>"
    let relations = ["parentheses", "bracket", "equals", "slash", "space", "hyphen"]
    let separators = ["horizontal", "diagonal", "vertical", "adjacent"]
    let variants = [
        ("omitted", ""),
        ("normal", "<time>\(fraction)</time>"),
        ("hidden", "<time print-object=\"no\">\(fraction)</time>"),
        ("unmeasured", "<time><senza-misura/></time>"),
        ("unmeasured-x", "<time><senza-misura>X</senza-misura></time>"),
        ("unmeasured-text", "<time><senza-misura>libero</senza-misura></time>")
    ] + separators.map { ("separator-\($0)", "<time separator=\"\($0)\">\(fraction)</time>") }
      + relations.map { ("relation-\($0)", "<time>\(fraction)<interchangeable><time-relation>\($0)</time-relation>\(alternate)</interchangeable></time>") }
    func score(_ time: String) throws -> MusicXMLScore {
        let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>"
        let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">
        <measure number="1"><attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>\(note)</measure>
        <measure number="2"><attributes>\(time)</attributes>\(note)</measure><measure number="3">\(note)</measure></part></score-partwise>
        """
        return try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    }
    let scores = try variants.map { try score($0.1) }
    let plan = makeTestScorePerformancePlan(from: scores[0])
    let projections = try scores.map { try ScoreNotationProjection(sourceScore: $0)
        .associatingPerformance(plan: plan, sourceScore: $0, performedScore: $0) }
    #expect(projections.allSatisfy { $0.performedOccurrences == projections[0].performedOccurrences })
    let timelines = try scores.map { try MusicXMLCoreMapping.attributeTimeline($0) }
    let contexts = timelines.map { GrandStaffNotationContext(attributeTimeline: $0, atTick: q) }
    let noMeter = GrandStaffNotationContext(attributeTimeline: ScoreAttributeTimeline(
        timeSignatureEvents: [], keySignatureEvents: scores[0].keySignatureEvents.map(MusicXMLCoreMapping.keySignatureEvent),
        clefEvents: scores[0].clefEvents.map(MusicXMLCoreMapping.clefEvent),
        displayStaffScopes: timelines[0].displayStaffScopes), atTick: q)
    let initial = GrandStaffNotationContext(attributeTimeline: timelines[0], atTick: 0)
    #expect(noMeter.trebleClef == initial.trebleClef)
    #expect(noMeter.bassClef == initial.bassClef)
    #expect(noMeter.keySignatures == initial.keySignatures)
    #expect(noMeter.meters.isEmpty)
    #expect(contexts[2].meters[1]?.totalBeats == 3)
    #expect(contexts[3].meters[1]?.isSenzaMisura == true)
    for index in variants.indices where variants[index].0.hasPrefix("relation-") {
        #expect(contexts[index].meters[1]?.components == [.init(beatGroups: [3], beatType: 4)])
        #expect(contexts[index].meters[1]?.totalBeats == 3)
    }
    let model = GrandStaffNotationPresentationViewModel()
    for width in [480, 800, 1600] {
        for theme in [ColorScheme.light, .dark] {
            func render(_ projection: ScoreNotationProjection, _ context: GrandStaffNotationContext) throws -> String {
                let presentation = model.makePresentation(size: CGSize(width: width, height: 320),
                    lineSpacing: 14, projection: projection, overlay: .empty, measureSpans: scores[0].measures.map(MusicXMLCoreMapping.measure),
                    context: context, focusedHand: nil, scrollTick: Double(q))
                return try notationRasterInk(presentation, colorScheme: theme).hash
            }
            let headers = try contexts.map { try render(projections[0], $0) }
            let inline = try projections.map { try render($0, initial) }
            let blankHeader = try render(projections[0], noMeter)
            #expect(headers[2] == blankHeader)
            #expect(headers[3] == blankHeader)
            #expect(inline[2] == inline[0])
            #expect(inline[3] == inline[0])
            let visible = variants.indices.filter { ![0, 2, 3].contains($0) }
            #expect(Set(visible.map { headers[$0] }).count == visible.count)
            #expect(Set(visible.map { inline[$0] }).count == visible.count)
            #expect(visible.allSatisfy { headers[$0] != blankHeader && inline[$0] != inline[0] })
            print("NOTATION_METER_APPEARANCE|\(width)|\(theme)|\(blankHeader)|\(headers.joined(separator: "|"))|\(inline.joined(separator: "|"))")
        }
    }
}

@MainActor
@Test
func meterWrittenStylesReachHeaderAndInlineCanvasWithoutChangingPerformance() throws {
    try PianoNotationFont.register()
    let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>"
    let fraction = "<beats>3</beats><beat-type>4</beat-type>"
    let alternate = "<interchangeable><time-relation>parentheses</time-relation><beats>6</beats><beat-type>8</beat-type></interchangeable>"
    func score(_ attributes: String, _ body: String) throws -> MusicXMLScore {
        let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">
        <measure number="1"><attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves></attributes>\(note)</measure>
        <measure number="2"><attributes><time \(attributes)>\(body)</time></attributes>\(note)</measure>
        <measure number="3">\(note)</measure></part></score-partwise>
        """
        return try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    }
    let variants = [
        ("", fraction + alternate),
        ("color=\"#FF0000\"", fraction + alternate),
        ("color=\"#800000FF\"", fraction + alternate),
        ("color=\"#00FF0000\"", fraction + alternate),
        ("font-size=\"18\"", fraction + alternate),
        ("font-size=\"x-small\"", fraction + alternate),
        ("", "<senza-misura>libero</senza-misura>"),
        ("font-family=\"Menlo\"", "<senza-misura>libero</senza-misura>"),
        ("font-weight=\"bold\"", "<senza-misura>libero</senza-misura>"),
        ("font-style=\"italic\"", "<senza-misura>libero</senza-misura>")
    ]
    let scores = try variants.map { try score($0.0, $0.1) }
    let plan = makeTestScorePerformancePlan(from: scores[0])
    let projections = try scores.map { try ScoreNotationProjection(sourceScore: $0)
        .associatingPerformance(plan: plan, sourceScore: $0, performedScore: $0) }
    #expect(projections.allSatisfy { $0.performedOccurrences == projections[0].performedOccurrences })
    let tick = ScoreTimebase.ticksPerQuarter
    let timelines = try scores.map { try MusicXMLCoreMapping.attributeTimeline($0) }
    let contexts = timelines.map { GrandStaffNotationContext(attributeTimeline: $0, atTick: tick) }
    let initial = GrandStaffNotationContext(attributeTimeline: timelines[0], atTick: 0)
    let model = GrandStaffNotationPresentationViewModel()
    for width in [480, 800, 1600] {
        for theme in [ColorScheme.light, .dark] {
            func render(_ projection: ScoreNotationProjection, _ context: GrandStaffNotationContext) throws -> NotationRasterInk {
                let presentation = model.makePresentation(size: CGSize(width: width, height: 320),
                    lineSpacing: 14, projection: projection, overlay: .empty, measureSpans: scores[0].measures.map(MusicXMLCoreMapping.measure),
                    context: context, focusedHand: nil, scrollTick: Double(tick))
                return try notationRasterInk(presentation, colorScheme: theme)
            }
            for samples in [try contexts.map { try render(projections[0], $0) },
                            try projections.map { try render($0, initial) }] {
                #expect(samples[1].red > 0 && samples[1].blue == 0)
                #expect(samples[2].blue > 0 && samples[2].red == 0)
                #expect(samples[3].red == 0 && samples[3].blue == 0 && samples[3].hash != samples[0].hash)
                #expect(Set([0, 4, 5].map { samples[$0].hash }).count == 3)
                #expect(Set((6...9).map { samples[$0].hash }).count == 4)
            }
            print("NOTATION_METER_STYLE|\(width)|\(theme)")
        }
    }
}

@MainActor
@Test
func writtenMeterCoordinatesAndAlignmentReachBothNativeRenderingPaths() throws {
    try PianoNotationFont.register()
    let q = ScoreTimebase.ticksPerQuarter
    let attributes = [
        "",
        "relative-x=\"20\" relative-y=\"10\"",
        "default-x=\"20\" relative-x=\"10\" default-y=\"-20\" relative-y=\"10\"",
        "default-x=\"30\" default-y=\"-10\"",
        "default-y=\"-10\"",
        "halign=\"center\" valign=\"top\"",
        "halign=\"right\" valign=\"bottom\"",
        "valign=\"baseline\""
    ]
    func score(_ style: String) throws -> MusicXMLScore {
        let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>"
        let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">
        <measure number="1"><attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves></attributes>\(note)</measure>
        <measure number="2"><attributes><time color="#FF0000" \(style)><senza-misura>libero</senza-misura></time></attributes>\(note)</measure>
        <measure number="3">\(note)</measure></part></score-partwise>
        """
        return try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    }
    let scores = try attributes.map(score)
    let plans = scores.map { makeTestScorePerformancePlan(from: $0) }
    #expect(plans.allSatisfy { $0.noteEvents == plans[0].noteEvents })
    let projections = try zip(plans, scores).map { try ScoreNotationProjection(sourceScore: $0.1)
        .associatingPerformance(plan: $0.0, sourceScore: $0.1, performedScore: $0.1) }
    #expect(projections.allSatisfy { $0.performedOccurrences == projections[0].performedOccurrences })
    let timelines = try scores.map { try MusicXMLCoreMapping.attributeTimeline($0) }
    let contexts = timelines.map { GrandStaffNotationContext(attributeTimeline: $0, atTick: q) }
    let initial = GrandStaffNotationContext(attributeTimeline: timelines[0], atTick: 0)
    let model = GrandStaffNotationPresentationViewModel()
    for width in [480, 800, 1600] {
        for theme in [ColorScheme.light, .dark] {
            func render(_ projection: ScoreNotationProjection, _ context: GrandStaffNotationContext) throws -> NotationRasterInk {
                let presentation = model.makePresentation(size: CGSize(width: width, height: 320),
                    lineSpacing: 14, projection: projection, overlay: .empty, measureSpans: scores[0].measures.map(MusicXMLCoreMapping.measure),
                    context: context, focusedHand: nil, scrollTick: Double(q))
                return try notationRasterInk(presentation, colorScheme: theme)
            }
            for variants in [try contexts.map { try render(projections[0], $0) },
                             try projections.map { try render($0, initial) }] {
                #expect(variants.allSatisfy { $0.red > 0 })
                #expect(variants[2].hash == variants[3].hash)
                #expect(Set([0, 1, 2, 4, 5, 6, 7].map { variants[$0].hash }).count == 7)
            }
            print("NOTATION_METER_POSITION|\(width)|\(theme)")
        }
    }
}

@MainActor
@Test(arguments: [1, 2], [-180, 180])
func displacedMeterInkRemainsVisibleAtViewportEdgesAndReservesItsWrittenExtent(staff: Int, offset: Int) throws {
    try PianoNotationFont.register()
    let q = ScoreTimebase.ticksPerQuarter
    let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>"
    let measures = (1...16).map { index in
        let attributes: String
        if index == 1 {
            attributes = "<attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves></attributes>"
        } else if index == 8 {
            attributes = "<attributes><time number=\"\(staff)\" color=\"#FF0000\" relative-x=\"\(offset)\" default-y=\"40\" font-size=\"18\"><beats>3</beats><beat-type>4</beat-type></time></attributes>"
        } else { attributes = "" }
        return "<measure number=\"\(index)\">\(attributes)\(note)</measure>"
    }.joined()
    let xml = "<score-partwise version=\"4.0\"><part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list><part id=\"P1\">\(measures)</part></score-partwise>"
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let plan = makeTestScorePerformancePlan(from: score)
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: plan, sourceScore: score, performedScore: score)
    let service = GrandStaffNotationLayoutService()
    let prepared = service.prepare(input: .init(projection: projection, measureSpans: score.measures.map(MusicXMLCoreMapping.measure)))
    let tick = 7 * q
    let size = CGSize(width: 480, height: 320)
    let capacity = GrandStaffNotationViewportLayoutService().horizontalStaffSpaceCapacity(size: size, lineSpacing: 14)
    let context = GrandStaffNotationContext(attributeTimeline: try MusicXMLCoreMapping.attributeTimeline(score), atTick: 0)
    let found = stride(from: 0, through: 15 * q, by: q / 16).first { scroll in
        let layout = service.makeLayout(prepared: prepared, context: context,
            viewportWidthStaffSpaces: capacity, scrollTick: Double(scroll))
        guard let change = layout.attributeChanges.first(where: { $0.tick == tick && $0.staffNumber == staff }),
              let ink = change.meterInk else { return false }
        let left = change.xPosition + ink.bounds.minX / capacity
        let right = change.xPosition + ink.bounds.maxX / capacity
        let anchorOutside = change.xPosition < -0.18 || change.xPosition > 1.18
        return anchorOutside && left > 0.12 && right < 0.95
    }
    let scroll = try #require(found)
    let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
        size: size, lineSpacing: 14, prepared: prepared, overlay: .empty, context: context,
        focusedHand: nil, scrollTick: Double(scroll))
    let change = try #require(presentation.notationLayout.attributeChanges.first { $0.tick == tick && $0.staffNumber == staff })
    let ink = try #require(change.meterInk)
    let viewport = presentation.viewportLayout
    let center = viewport.yPosition(staffStep: 4, staffNumber: staff) + viewport.canvasYOffset
    #expect(center - ink.bounds.maxY * viewport.lineSpacing >= 0)
    #expect(center - ink.bounds.minY * viewport.lineSpacing <= viewport.requiredHeight)
    let pixels = try notationRasterInk(presentation)
    #expect(pixels.red > 0)
    print("NOTATION_METER_EDGE|\(staff)|\(offset)|\(scroll)|\(pixels.red)")
}
