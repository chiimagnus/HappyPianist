import Foundation
@testable import MusicXML
import Testing

private let tiedTempoContent = "<beat-unit>quarter</beat-unit><beat-unit-tied><beat-unit>eighth</beat-unit></beat-unit-tied><per-minute>80</per-minute>"

private func metronomeTempoDocument(
    _ content: String, timewise: Bool, attributes: String = "",
    directionTail: String = "<staff>1</staff>", trailer: String = ""
) -> Data {
    let header = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
    let body = """
    <attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time></attributes>
    <direction placement="above"><direction-type><metronome id="tied-rate"\(attributes)>\(content)</metronome></direction-type>\(directionTail)</direction>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>16</duration><type>whole</type></note>\(trailer)
    """
    let root = timewise ? "score-timewise" : "score-partwise"
    let measures = timewise
        ? "<measure number=\"1\"><part id=\"P1\">\(body)</part></measure>"
        : "<part id=\"P1\"><measure number=\"1\">\(body)</measure></part>"
    return Data("<\(root) version=\"4.0\">\(header)\(measures)</\(root)>".utf8)
}

private func parseMetronomeTempo(_ data: Data, named name: String) throws -> MusicXMLScore {
    if let directory = ProcessInfo.processInfo.environment["HAPPYPIANIST_METRONOME_TEMPO_EVIDENCE"] {
        let url = URL(fileURLWithPath: directory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try data.write(to: url.appendingPathComponent(name + ".musicxml"))
    }
    let score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: data)
    #expect(score.source?.originalData == data)
    #expect(score.notes.count == 1 && score.notes.first?.durationTicks == 15360)
    return score
}

@Test(arguments: [false, true])
private func metronomeTiedRateUsesWholeBeatGroup(timewise: Bool) throws {
    let data = metronomeTempoDocument(tiedTempoContent, timewise: timewise)
    let score = try parseMetronomeTempo(data, named: timewise ? "tied-rate-timewise" : "tied-rate-partwise")
    let event = try #require(score.tempoEvents.first)
    #expect(score.tempoEvents.count == 1)
    #expect(event.quarterBPM == 120)
    #expect(event.source == .metronome && event.tick == 0)
    #expect(event.notationBeatUnits == [.init(noteType: .quarter), .init(noteType: .eighth)])
    #expect(event.hasWrittenMetronomeNotation)
    #expect(event.notationPerMinute == 80)
    #expect(score.writtenDirections.first?.content.resolvedPoint()?.kind == .tempo)
}

@Test(arguments: MusicXMLNoteType.allCases)
private func metronomeTempoAllWrittenUnitsAndLocalDots(type: MusicXMLNoteType) throws {
    // Quarter-beat rates for a metronome marking of 64, independent of the decoder.
    let rates: [MusicXMLNoteType: Double] = [
        .maxima: 2048, .long: 1024, .breve: 512, .whole: 256, .half: 128,
        .quarter: 64, .eighth: 32, .sixteenth: 16, .thirtySecond: 8, .sixtyFourth: 4,
        .oneHundredTwentyEighth: 2, .twoHundredFiftySixth: 1,
        .fiveHundredTwelfth: 0.5, .oneThousandTwentyFourth: 0.25
    ]
    for (dots, multiplier) in [(0, 1.0), (1, 1.5), (3, 1.875)] {
        for timewise in [false, true] {
            let content = "<beat-unit>\(type.rawValue)</beat-unit>"
                + String(repeating: "<beat-unit-dot/>", count: dots) + "<per-minute>64</per-minute>"
            let score = try parseMetronomeTempo(metronomeTempoDocument(content, timewise: timewise),
                named: "unit-\(type.rawValue)-dots\(dots)-\(timewise)")
            let event = try #require(score.tempoEvents.first)
            #expect(score.tempoEvents.count == 1)
            #expect(event.quarterBPM == rates[type]! * multiplier)
            #expect(event.notationBeatUnits == [.init(noteType: type, dotCount: dots)])
            #expect(event.notationPerMinute == 64)
        }
    }
}

@Test(arguments: [false, true])
private func metronomeTempoTiedGroupsKeepEachUnitsDots(timewise: Bool) throws {
    let cases: [(String, String, Double, String, Int)] = [
        ("mixed-dots", "<beat-unit>whole</beat-unit><beat-unit-dot/><beat-unit-tied><beat-unit>quarter</beat-unit><beat-unit-dot/><beat-unit-dot/></beat-unit-tied><beat-unit-tied><beat-unit>16th</beat-unit><beat-unit-dot/><beat-unit-dot/><beat-unit-dot/></beat-unit-tied><per-minute>40</per-minute>", 328.75, "whole", 1),
        ("mensural-and-shortest", "<beat-unit>maxima</beat-unit><beat-unit-tied><beat-unit>long</beat-unit><beat-unit-dot/></beat-unit-tied><beat-unit-tied><beat-unit>1024th</beat-unit><beat-unit-dot/></beat-unit-tied><per-minute>2</per-minute>", 112.01171875, "maxima", 0),
        ("independent-dots", "<beat-unit>quarter</beat-unit><beat-unit-tied><beat-unit>eighth</beat-unit><beat-unit-dot/></beat-unit-tied><beat-unit-tied><beat-unit>eighth</beat-unit><beat-unit-dot/><beat-unit-dot/></beat-unit-tied><per-minute>80</per-minute>", 210, "quarter", 0),
        ("four-quarters", "<beat-unit>quarter</beat-unit>" + String(repeating: "<beat-unit-tied><beat-unit>quarter</beat-unit></beat-unit-tied>", count: 3) + "<per-minute>30</per-minute>", 120, "quarter", 0),
        ("fractional-rate", tiedTempoContent.replacingOccurrences(of: ">80<", with: ">80.5<"), 120.75, "quarter", 0),
        ("many-dots", "<beat-unit>quarter</beat-unit>" + String(repeating: "<beat-unit-dot/>", count: 2048) + "<per-minute>60</per-minute>", 120, "quarter", 2048),
        ("long-chain", "<beat-unit>1024th</beat-unit>" + String(repeating: "<beat-unit-tied><beat-unit>1024th</beat-unit></beat-unit-tied>", count: 255) + "<per-minute>60</per-minute>", 60, "1024th", 0)
    ]
    for (name, content, expected, first, dots) in cases {
        let score = try parseMetronomeTempo(metronomeTempoDocument(content, timewise: timewise),
            named: "\(name)-\(timewise)")
        let event = try #require(score.tempoEvents.first)
        #expect(score.tempoEvents.count == 1 && event.quarterBPM == expected)
        #expect(event.notationBeatUnits.first?.noteType.rawValue == first
            && event.notationBeatUnits.first?.dotCount == dots)
        let written = try #require(score.writtenDirections.first?.content.resolvedPoint())
        let writtenUnits = written.runs.flatMap { run -> [MusicXMLBeatUnit] in
            switch run {
            case let .beat(unit): [unit]
            case let .rhythm(rhythm): rhythm.notes
            default: []
            }
        }
        #expect(event.notationBeatUnits == writtenUnits)
        #expect(event.sourceDeclarations.count == 1)
        #expect(event.sourceDeclarations.first?.notationBeatUnits == writtenUnits)
        #expect(event.sourceDeclarations.first?.quarterBPM == expected)
    }
}

@Test(arguments: [false, true])
private func metronomeTempoNumericTextRetainsSourceAndFinitePositiveBoundary(timewise: Bool) throws {
    let accepted: [(String, Double)] = [
        ("80", 80), (" 80 ", 80), ("\t\n80.5\n", 80.5), ("\u{00a0}80\u{00a0}", 80),
        ("8e1", 80), ("+80", 80), ("080", 80), ("1e-2", 0.01),
        ("1e306", 1e306), ("1e-300", 1e-300)
    ]
    for (ordinal, value) in accepted.enumerated() {
        let content = "<beat-unit>quarter</beat-unit><per-minute>\(value.0)</per-minute>"
        let score = try parseMetronomeTempo(metronomeTempoDocument(content, timewise: timewise),
            named: "numeric-accepted-\(ordinal)-\(timewise)")
        #expect(score.tempoEvents.map(\.quarterBPM) == [value.1])
        let element = try #require(score.writtenDirections.first?.sourceElement)
        #expect(element.children.last?.text == value.0)
    }
    let rejected = ["", " ", "ca. 80", "80–84", "80 84", "80,5", "0", "-80", "NaN", "INF", "infinity", "1e309"]
    for (ordinal, value) in rejected.enumerated() {
        let content = "<beat-unit>quarter</beat-unit><per-minute>\(value)</per-minute>"
        let score = try parseMetronomeTempo(metronomeTempoDocument(content, timewise: timewise),
            named: "numeric-rejected-\(ordinal)-\(timewise)")
        #expect(score.tempoEvents.isEmpty)
        #expect(score.writtenDirections.first?.content.resolvedPoint()?.kind == .tempo)
        #expect(score.writtenDirections.first?.sourceElement?.children.last?.text == value)
    }
    for (name, content) in [
        ("overflow", "<beat-unit>maxima</beat-unit><per-minute>1e308</per-minute>"),
        ("underflow", "<beat-unit>1024th</beat-unit><per-minute>5e-324</per-minute>")
    ] {
        let score = try parseMetronomeTempo(metronomeTempoDocument(content, timewise: timewise),
            named: "\(name)-\(timewise)")
        #expect(score.tempoEvents.isEmpty)
        #expect(score.writtenDirections.first?.content.resolvedPoint()?.kind == .tempo)
    }
}

@Test(arguments: [false, true])
private func metronomeTempoRejectsPartialGrammarWithoutDiscardingSource(timewise: Bool) throws {
    let invalid = [
        "<beat-unit> quarter </beat-unit><per-minute>80</per-minute>",
        "<beat-unit>Quarter</beat-unit><per-minute>80</per-minute>",
        "<beat-unit>unknown</beat-unit><per-minute>80</per-minute>",
        "<beat-unit>quarter</beat-unit>",
        "<per-minute>80</per-minute>",
        "<beat-unit>quarter</beat-unit><per-minute>80</per-minute><per-minute>120</per-minute>",
        "<beat-unit>quarter</beat-unit><per-minute>80</per-minute><beat-unit>eighth</beat-unit>",
        "<beat-unit>quarter</beat-unit><beat-unit-tied/><per-minute>80</per-minute>",
        "<beat-unit-dot/><beat-unit>quarter</beat-unit><per-minute>80</per-minute>",
        "<beat-unit>quarter</beat-unit><beat-unit-dot>text</beat-unit-dot><per-minute>80</per-minute>",
        "<beat-unit>quarter</beat-unit><per-minute><words>80</words></per-minute>",
        "<metronome>" + tiedTempoContent + "</metronome>",
        "unexpected" + tiedTempoContent
    ]
    for (ordinal, content) in invalid.enumerated() {
        let score = try parseMetronomeTempo(metronomeTempoDocument(content, timewise: timewise),
            named: "invalid-grammar-\(ordinal)-\(timewise)")
        #expect(score.tempoEvents.isEmpty)
        #expect(score.writtenDirections.first?.content.payload == .unsupported("metronome"))
        #expect(score.writtenDirections.first?.sourceElement != nil)
    }
}

@Test(arguments: [false, true])
private func metronomeTempoAppearanceAndEditorialDoNotChangePlayback(timewise: Bool) throws {
    for (ordinal, attributes) in [
        "", " print-object=\"no\"", " parentheses=\"yes\"",
        " font-size=\"900\" color=\"#FF0000\" default-x=\"-20\" relative-y=\"15\""
    ].enumerated() {
        let score = try parseMetronomeTempo(metronomeTempoDocument(tiedTempoContent,
            timewise: timewise, attributes: attributes), named: "appearance-\(ordinal)-\(timewise)")
        #expect(score.tempoEvents.map(\.quarterBPM) == [120])
        #expect(score.tempoEvents.first?.hasWrittenMetronomeNotation == true)
    }
    let reference = try parseMetronomeTempo(metronomeTempoDocument(tiedTempoContent, timewise: timewise,
        directionTail: "<level reference=\"yes\">reference</level><staff>1</staff>"),
        named: "editorial-reference-\(timewise)")
    #expect(reference.tempoEvents.isEmpty)
    #expect(reference.writtenDirections.first?.content.resolvedPoint()?.kind == .tempo)
}

@Test(arguments: [false, true])
private func metronomeTempoSoundPriorityOffsetsAndDeclarationsSurvive(timewise: Bool) throws {
    let sameTick = try parseMetronomeTempo(metronomeTempoDocument(tiedTempoContent, timewise: timewise,
        directionTail: "<offset sound=\"yes\">4</offset><staff>2</staff><sound tempo=\"90\"/>"),
        named: "sound-same-tick-\(timewise)")
    let event = try #require(sameTick.tempoEvents.first)
    #expect(sameTick.tempoEvents.count == 1)
    #expect(event.tick == 3840 && event.quarterBPM == 90 && event.source == .sound)
    #expect(event.scope.staff == 2 && event.scope.partID == "P1" && event.placementToken == "above")
    #expect(event.notationBeatUnits == [.init(noteType: .quarter), .init(noteType: .eighth)])
    #expect(event.notationPerMinute == 80)
    #expect(event.sourceID == sameTick.writtenDirections.first?.sourceID)
    #expect(event.sourceDeclarations.map(\.quarterBPM) == [120, 90])
    #expect(event.sourceDeclarations.map(\.source) == [.metronome, .sound])
    #expect(event.sourceDeclarations.allSatisfy { $0.tick == 3840 && $0.scope.staff == 2 })
    #expect(event.sourceDeclarations.allSatisfy { $0.sourceID == event.sourceID })
    #expect(event.sourceDeclarations.map(\.notationBeatUnits) == [event.notationBeatUnits, []])

    let soundOffset = try parseMetronomeTempo(metronomeTempoDocument(tiedTempoContent, timewise: timewise,
        directionTail: "<offset sound=\"yes\">4</offset><staff>1</staff><sound tempo=\"90\"><offset>8</offset></sound>"),
        named: "sound-own-offset-\(timewise)")
    #expect(soundOffset.tempoEvents.map(\.tick) == [3840, 7680])
    #expect(soundOffset.tempoEvents.map(\.quarterBPM) == [120, 90])

    let displayOffset = try parseMetronomeTempo(metronomeTempoDocument(tiedTempoContent, timewise: timewise,
        directionTail: "<offset sound=\"no\">4</offset><staff>1</staff>"),
        named: "offset-display-only-\(timewise)")
    #expect(displayOffset.tempoEvents.map(\.tick) == [0])
    #expect(displayOffset.writtenDirections.first?.tick == 3840)
    let defaultOffset = try parseMetronomeTempo(metronomeTempoDocument(tiedTempoContent, timewise: timewise,
        directionTail: "<offset>4</offset><staff>1</staff><sound tempo=\"90\"><offset>8</offset></sound>"),
        named: "offset-default-visual-\(timewise)")
    #expect(defaultOffset.tempoEvents.map(\.tick) == [0, 7680])
    #expect(defaultOffset.tempoEvents.map(\.quarterBPM) == [120, 90])
    #expect(defaultOffset.writtenDirections.first?.tick == 3840)

    for sound in ["0", "-1", "NaN", "1e309"] {
        let score = try parseMetronomeTempo(metronomeTempoDocument(tiedTempoContent, timewise: timewise,
            directionTail: "<staff>1</staff><sound tempo=\"\(sound)\"/>"),
            named: "sound-invalid-\(sound)-\(timewise)")
        #expect(score.tempoEvents.map(\.quarterBPM) == [120])
        #expect(score.tempoEvents.first?.source == .metronome)
        #expect(score.tempoEvents.first?.sourceDeclarations.count == 1)
    }
}

@Test(arguments: [false, true])
private func metronomeTempoSeparateSoundDirectionKeepsWrittenScopeAndIdentity(timewise: Bool) throws {
    let source = String(decoding: metronomeTempoDocument(tiedTempoContent, timewise: timewise,
        directionTail: "<staff>2</staff>"), as: UTF8.self)
    let sound = "<direction><direction-type><words/></direction-type><staff>1</staff><sound tempo=\"90\"/></direction>"
    for before in [false, true] {
        let xml = before
            ? source.replacingOccurrences(of: "<direction placement=", with: sound + "<direction placement=")
            : source.replacingOccurrences(of: "</direction>", with: "</direction>" + sound)
        let score = try parseMetronomeTempo(Data(xml.utf8), named: "separate-sound-\(before)-\(timewise)")
        let event = try #require(score.tempoEvents.first)
        #expect(score.tempoEvents.count == 1 && event.quarterBPM == 90 && event.source == .sound)
        #expect(event.scope.staff == 2 && event.placementToken == "above")
        #expect(event.sourceID == score.writtenDirections.first { $0.content.resolvedPoint()?.kind == .tempo }?.sourceID)
        #expect(event.notationBeatUnits == [.init(noteType: .quarter), .init(noteType: .eighth)])
        #expect(event.notationPerMinute == 80)
        #expect(Set(event.sourceDeclarations.compactMap(\.sourceID)).count == 2)
        #expect(event.sourceDeclarations.first { $0.source == .metronome }?.notationBeatUnits == event.notationBeatUnits)
        #expect(event.sourceDeclarations.first { $0.source == .sound }?.notationBeatUnits.isEmpty == true)
    }
}

@Test(arguments: [false, true])
private func metronomeTempoRepeatsPreserveSourceAndVisitIdentity(timewise: Bool) throws {
    let source = try parseMetronomeTempo(metronomeTempoDocument(tiedTempoContent, timewise: timewise,
        trailer: "<barline location=\"right\"><repeat direction=\"backward\"/></barline>"),
        named: "repeat-\(timewise)")
    let expansion = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
    #expect(expansion.didExpand && expansion.approximationReason == nil)
    let events = expansion.score.tempoEvents
    #expect(events.map(\.tick) == [0, 15360])
    #expect(events.map(\.quarterBPM) == [120, 120])
    #expect(events.allSatisfy { $0.notationBeatUnits == [.init(noteType: .quarter), .init(noteType: .eighth)] })
    #expect(events.map(\.performedOccurrenceIndex) == [0, 1])
    #expect(Set(events.compactMap(\.sourceID)).count == 1)
    #expect(Set(events.compactMap(\.performedID)).count == 2)
    #expect(events.allSatisfy { $0.sourceDeclarations == source.tempoEvents.first?.sourceDeclarations })
    #expect(expansion.score.notes.count == 2)
    #expect(expansion.score.source == source.source)
}

@Test(arguments: [false, true])
private func metronomeTempoAdjacentRelationsCannotReusePreviousRate(timewise: Bool) throws {
    let relation = "<beat-unit>quarter</beat-unit><beat-unit>eighth</beat-unit>"
    let base = String(decoding: metronomeTempoDocument(tiedTempoContent, timewise: timewise), as: UTF8.self)
    let more = "<direction-type><metronome>" + relation + "</metronome></direction-type>"
        + "<direction-type><metronome><beat-unit>half</beat-unit><per-minute>50</per-minute></metronome></direction-type>"
        + "<direction-type><metronome><metronome-arrows/><metronome-note><metronome-type>quarter</metronome-type></metronome-note></metronome></direction-type>"
    let data = Data(base.replacingOccurrences(of: "</direction-type><staff>", with: "</direction-type>" + more + "<staff>").utf8)
    let score = try parseMetronomeTempo(data, named: "adjacent-relations-\(timewise)")
    #expect(score.writtenDirections.count == 4)
    #expect(score.writtenDirections.allSatisfy { $0.content.resolvedPoint()?.kind == .tempo })
    #expect(score.tempoEvents.map(\.quarterBPM) == [100])
    #expect(score.tempoEvents.first?.sourceDeclarations.map(\.quarterBPM) == [120, 100])
}
