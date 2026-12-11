import Foundation
import MusicCore
import MusicXML
@testable import PianoNotation
@testable import Practice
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
        return try MusicXMLParser().parse(data: Data(xml.utf8))
    }
    let written = try score(symbol)
    let normal = try score("normal")
    let tick = ScoreTimebase.ticksPerQuarter
    let writtenTimeline = ScoreAttributeTimeline(timeSignatureEvents: written.timeSignatureEvents,
        keySignatureEvents: written.keySignatureEvents, clefEvents: written.clefEvents)
    let normalTimeline = ScoreAttributeTimeline(timeSignatureEvents: normal.timeSignatureEvents,
        keySignatureEvents: normal.keySignatureEvents, clefEvents: normal.clefEvents)
    #expect(writtenTimeline.meter(atTick: tick)?.symbolToken == symbol)
    #expect(writtenTimeline.meter(atTick: tick)?.components == normalTimeline.meter(atTick: tick)?.components)
    let plan = makeTestScorePerformancePlan(from: normal)
    let writtenProjection = ScoreNotationProjection(plan: plan, sourceScore: written)
    let normalProjection = ScoreNotationProjection(plan: plan, sourceScore: normal)
    #expect(writtenProjection.performedOccurrences == normalProjection.performedOccurrences)
    let model = GrandStaffNotationPresentationViewModel()
    let writtenContext = GrandStaffNotationContext(attributeTimeline: writtenTimeline, atTick: tick)
    let normalContext = GrandStaffNotationContext(attributeTimeline: normalTimeline, atTick: tick)
    let initialContext = GrandStaffNotationContext(attributeTimeline: normalTimeline, atTick: 0)
    for width in [480, 800, 1600] {
        for theme in [ColorScheme.light, .dark] {
            func ink(_ projection: ScoreNotationProjection, _ context: GrandStaffNotationContext) throws -> String {
                let presentation = model.makePresentation(size: CGSize(width: width, height: 320),
                    lineSpacing: 14, projection: projection, overlay: .empty, measureSpans: normal.measures,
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
        return try MusicXMLParser().parse(data: Data(xml.utf8))
    }
    let scores = try [normal, additive, composite, normal + lower].map(score)
    let plan = makeTestScorePerformancePlan(from: scores[0])
    let projections = scores.map { ScoreNotationProjection(plan: plan, sourceScore: $0) }
    #expect(projections.allSatisfy { $0.performedOccurrences == projections[0].performedOccurrences })
    let timelines = scores.map { ScoreAttributeTimeline(timeSignatureEvents: $0.timeSignatureEvents,
        keySignatureEvents: $0.keySignatureEvents, clefEvents: $0.clefEvents) }
    let contexts = timelines.map { GrandStaffNotationContext(attributeTimeline: $0, atTick: q) }
    #expect(contexts[1].meters[1]?.components == [.init(beatGroups: [3, 2], beatType: 8)])
    #expect(contexts[2].meters[1]?.components == [.init(beatGroups: [3], beatType: 8), .init(beatGroups: [2], beatType: 8)])
    #expect(contexts[3].meters[1]?.displayText == "5/8")
    #expect(contexts[3].meters[2]?.symbolToken == "cut")
    #expect(projections[3].attributeChanges.first { $0.staff == 1 && $0.tick == q }?.meter?.displayText == "5/8")
    #expect(projections[3].attributeChanges.first { $0.staff == 2 && $0.tick == q }?.meter?.symbolToken == "cut")
    let model = GrandStaffNotationPresentationViewModel()
    let initialContext = GrandStaffNotationContext(attributeTimeline: timelines[0], atTick: 0)
    for width in [480, 800, 1600] {
        for theme in [ColorScheme.light, .dark] {
            func render(_ projection: ScoreNotationProjection, _ context: GrandStaffNotationContext) throws -> String {
                let presentation = model.makePresentation(size: CGSize(width: width, height: 320),
                    lineSpacing: 14, projection: projection, overlay: .empty, measureSpans: scores[0].measures,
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
        return try MusicXMLParser().parse(data: Data(xml.utf8))
    }
    let scores = try variants.map { try score($0.1) }
    let plan = makeTestScorePerformancePlan(from: scores[0])
    let projections = scores.map { ScoreNotationProjection(plan: plan, sourceScore: $0) }
    #expect(projections.allSatisfy { $0.performedOccurrences == projections[0].performedOccurrences })
    let timelines = scores.map { ScoreAttributeTimeline(timeSignatureEvents: $0.timeSignatureEvents,
        keySignatureEvents: $0.keySignatureEvents, clefEvents: $0.clefEvents) }
    let contexts = timelines.map { GrandStaffNotationContext(attributeTimeline: $0, atTick: q) }
    let noMeter = GrandStaffNotationContext(attributeTimeline: ScoreAttributeTimeline(
        timeSignatureEvents: [], keySignatureEvents: scores[0].keySignatureEvents,
        clefEvents: scores[0].clefEvents), atTick: q)
    let initial = GrandStaffNotationContext(attributeTimeline: timelines[0], atTick: 0)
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
                    lineSpacing: 14, projection: projection, overlay: .empty, measureSpans: scores[0].measures,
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
        return try MusicXMLParser().parse(data: Data(xml.utf8))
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
    let projections = scores.map { ScoreNotationProjection(plan: plan, sourceScore: $0) }
    #expect(projections.allSatisfy { $0.performedOccurrences == projections[0].performedOccurrences })
    let tick = ScoreTimebase.ticksPerQuarter
    let timelines = scores.map { ScoreAttributeTimeline(timeSignatureEvents: $0.timeSignatureEvents,
        keySignatureEvents: $0.keySignatureEvents, clefEvents: $0.clefEvents) }
    let contexts = timelines.map { GrandStaffNotationContext(attributeTimeline: $0, atTick: tick) }
    let initial = GrandStaffNotationContext(attributeTimeline: timelines[0], atTick: 0)
    let model = GrandStaffNotationPresentationViewModel()
    for width in [480, 800, 1600] {
        for theme in [ColorScheme.light, .dark] {
            func render(_ projection: ScoreNotationProjection, _ context: GrandStaffNotationContext) throws -> NotationRasterInk {
                let presentation = model.makePresentation(size: CGSize(width: width, height: 320),
                    lineSpacing: 14, projection: projection, overlay: .empty, measureSpans: scores[0].measures,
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
