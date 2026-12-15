import Foundation
@testable import MusicXML
import Testing

private let metronomeExamples: [(String, String)] = [
    ("tied-rate", "<beat-unit>eighth</beat-unit><beat-unit-tied><beat-unit>eighth</beat-unit><beat-unit-dot/></beat-unit-tied><per-minute font-family=\"Menlo\" font-size=\"18\">ca. 80–84</per-minute>"),
    ("tied-equation", "<beat-unit>quarter</beat-unit><beat-unit-tied><beat-unit>eighth</beat-unit></beat-unit-tied><beat-unit>half</beat-unit><beat-unit-tied><beat-unit>quarter</beat-unit></beat-unit-tied>"),
    ("swing", "<metronome-note><metronome-type>eighth</metronome-type><metronome-beam>begin</metronome-beam></metronome-note><metronome-note><metronome-type>eighth</metronome-type><metronome-beam>end</metronome-beam></metronome-note><metronome-relation>equals</metronome-relation><metronome-note><metronome-type>quarter</metronome-type><metronome-tuplet type=\"start\" bracket=\"yes\" show-number=\"actual\"><actual-notes>3</actual-notes><normal-notes>2</normal-notes><normal-type>eighth</normal-type></metronome-tuplet></metronome-note><metronome-note><metronome-type>eighth</metronome-type><metronome-tuplet type=\"stop\"><actual-notes>3</actual-notes><normal-notes>2</normal-notes><normal-type>eighth</normal-type></metronome-tuplet></metronome-note>"),
    ("arrows-tie", "<metronome-arrows/><metronome-note><metronome-type>eighth</metronome-type><metronome-tied type=\"start\"/></metronome-note><metronome-note><metronome-type>eighth</metronome-type><metronome-dot/><metronome-tied type=\"stop\"/></metronome-note><metronome-relation/><metronome-note><metronome-type>quarter</metronome-type></metronome-note>"),
    ("single-group", "<metronome-note><metronome-type>half</metronome-type><metronome-dot/></metronome-note>"),
]

private func metronomeDocument(_ content: String, timewise: Bool) -> Data {
    let header = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
    let body = "<attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time></attributes><direction placement=\"above\"><direction-type><metronome id=\"metric-1\" color=\"#FF0000\">\(content)</metronome></direction-type><staff>1</staff></direction><note><pitch><step>C</step><octave>4</octave></pitch><duration>16</duration><type>whole</type></note>"
    let root = timewise ? "score-timewise" : "score-partwise"
    let measures = timewise ? "<measure number=\"1\"><part id=\"P1\">\(body)</part></measure>" : "<part id=\"P1\"><measure number=\"1\">\(body)</measure></part>"
    return Data("<\(root) version=\"4.0\">\(header)\(measures)</\(root)>".utf8)
}

@Test(arguments: [false, true])
private func completeMetronomeGrammarIsVisibleWithoutChangingSourceIdentity(timewise: Bool) throws {
    for (name, content) in metronomeExamples {
        let data = metronomeDocument(content, timewise: timewise)
        let score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: data)
        let declaration = try #require(score.writtenDirections.first)
        let element = try #require(declaration.sourceElement)
        #expect(element.attributes["id"] == "metric-1")
        #expect(element.children.count > 0)
        #expect(declaration.content.resolvedPoint()?.kind == .tempo, "\(name) must remain a visible metronome")
        #expect(score.source?.originalData == data)
        #expect(score.notes.count == 1 && score.notes.first?.durationTicks == 15360)
    }
}


private func metronomePoint(_ content: String, attributes: String = "", timewise: Bool = false) throws -> MusicXMLPointContent {
    let data = metronomeDocument(content, timewise: timewise)
    let xml = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "id=\"metric-1\"", with: "id=\"metric-1\" " + attributes)
    let score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: Data(xml.utf8))
    return try #require(score.writtenDirections.first?.content.resolvedPoint())
}
private func metronomeRhythms(_ point: MusicXMLPointContent) -> [MusicXMLMetronomeRhythm] {
    point.runs.compactMap {
        switch $0 {
        case let .rhythm(value): value
        case let .beat(value): .init(notes: [value])
        default: nil
        }
    }
}
private func metronomeNote(_ type: String = "eighth", _ tail: String = "") -> String {
    "<metronome-note><metronome-type>\(type)</metronome-type>\(tail)</metronome-note>"
}

@Test(arguments: MusicXMLNoteType.allCases)
private func metronomeAllFourteenTypesAndDotsRemainWritten(type: MusicXMLNoteType) throws {
    for dots in [0, 1, 3] {
        for timewise in [false, true] {
            let beat = "<beat-unit>\(type.rawValue)</beat-unit>" + String(repeating: "<beat-unit-dot/>", count: dots)
            let note = metronomeNote(type.rawValue, String(repeating: "<metronome-dot/>", count: dots))
            for content in [beat + "<per-minute>circa 60–72</per-minute>", note] {
                let point = try metronomePoint(content, timewise: timewise)
                let unit = try #require(metronomeRhythms(point).first?.notes.first)
                #expect(unit.noteType == type && unit.dotCount == dots)
            }
        }
    }
}

@Test
private func metronomeTiedChainsAndLocalRateTypographyHaveExactMeaning() throws {
    let point = try metronomePoint("<beat-unit>quarter</beat-unit><beat-unit-tied><beat-unit>eighth</beat-unit><beat-unit-dot/></beat-unit-tied><beat-unit-tied><beat-unit>16th</beat-unit></beat-unit-tied><per-minute font-family=\"Menlo\" font-size=\"18\" font-weight=\"bold\" font-style=\"italic\">  ca. 80 – 84  </per-minute>", attributes: "parentheses=\"yes\" font-family=\"Times\" font-size=\"10\"")
    let rhythm = try #require(metronomeRhythms(point).first)
    #expect(rhythm.notes.map(\.noteType) == [.quarter, .eighth, .sixteenth])
    #expect(rhythm.notes.map(\.dotCount) == [0, 1, 0])
    #expect(rhythm.ties == [.init(start: 0, end: 1), .init(start: 1, end: 2)])
    #expect(point.text == "(♩ ♪. 16th =   ca. 80 – 84  )")
    let texts = point.runs.compactMap { run -> (String, MusicXMLStyle)? in
        if case let .text(text, style) = run { return (text, style) }; return nil
    }
    let rate = try #require(texts.first { $0.0.contains("ca.") })
    #expect(rate.0 == "  ca. 80 – 84  ")
    #expect(rate.1.fontFamilies == ["Menlo"] && rate.1.fontSize == .points(18))
    #expect(rate.1.fontStyle == .italic && rate.1.fontWeight == .bold && rate.1.preservesWhitespace == true)
    #expect(try metronomePoint("<beat-unit>quarter</beat-unit><per-minute/>").text == "♩ = ")
}

@Test
private func metronomeBeamsKeepLevelsContinuationsAndHooks() throws {
    let beam: (Int, String) -> String = { "<metronome-beam number=\"\($0)\">\($1)</metronome-beam>" }
    let deep = try metronomePoint(
        metronomeNote("1024th", (1...8).map { beam($0, "begin") }.joined()) +
        metronomeNote("1024th", (1...8).map { beam($0, "continue") }.joined()) +
        metronomeNote("1024th", (1...8).map { beam($0, "end") }.joined()))
    let group = try #require(metronomeRhythms(deep).first)
    #expect(group.beams.count == 8 && Set(group.beams.map(\.level)) == Set(1...8))
    #expect(group.beams.allSatisfy { $0.span == .init(start: 0, end: 2) && $0.hook == nil })
    let hooked = try metronomePoint(metronomeNote("16th", beam(1, "begin") + beam(2, "forward hook")) +
        metronomeNote("eighth", beam(1, "continue")) +
        metronomeNote("16th", beam(1, "end") + beam(2, "backward hook")))
    let hooks = try #require(metronomeRhythms(hooked).first)
    #expect(hooks.beams.filter { $0.hook != nil }.map(\.hook) == [.forward, .backward])
    #expect(hooks.beams.filter { $0.hook != nil }.map(\.span) == [.init(start: 0, end: 0), .init(start: 2, end: 2)])
}

@Test
private func metronomeTupletRatioTypeDotsAndArrowsAreIndependent() throws {
    let start = "<metronome-tuplet type=\" start \" bracket=\" no \" show-number=\" both \"><actual-notes>+3</actual-notes><normal-notes>2</normal-notes><normal-type>eighth</normal-type><normal-dot/><normal-dot/></metronome-tuplet>"
    let stop = "<metronome-tuplet type=\"stop\"><actual-notes>3</actual-notes><normal-notes>2</normal-notes></metronome-tuplet>"
    for relation in ["", "equals"] {
        let point = try metronomePoint("<metronome-arrows/>" + metronomeNote("quarter", start) + metronomeNote("eighth", stop) +
            "<metronome-relation>\(relation)</metronome-relation>" + metronomeNote("half"))
        #expect(point.runs.first == .metronomeArrow(isLeading: true))
        #expect(point.runs.last == .metronomeArrow(isLeading: false))
        #expect(point.runs.contains(.text(" = ")))
        let tuplet = try #require(metronomeRhythms(point).first?.tuplets.first)
        #expect(tuplet.span == .init(start: 0, end: 1))
        #expect(tuplet.actualNotes == 3 && tuplet.normalNotes == 2 && tuplet.normalType == .eighth)
        #expect(tuplet.normalDots == 2 && tuplet.bracket == false && tuplet.showNumber == .both)
    }
}

@Test
private func metronomeUnknownStringsAndUnmatchedStructuresStayUnsupported() throws {
    let invalid: [String] = [
        "<beat-unit> quarter </beat-unit><per-minute>80</per-minute>",
        "<beat-unit>Quarter</beat-unit><per-minute>80</per-minute>",
        metronomeNote(" eighth "), metronomeNote("EIGHTH"),
        metronomeNote("eighth", "<metronome-beam>begin </metronome-beam>") + metronomeNote("eighth", "<metronome-beam>end</metronome-beam>"),
        metronomeNote("eighth", "<metronome-beam number=\"9\">forward hook</metronome-beam>"),
        metronomeNote("eighth", "<metronome-beam>begin</metronome-beam>"),
        metronomeNote("eighth", "<metronome-beam>end</metronome-beam>"),
        metronomeNote("eighth", "<metronome-tied type=\"start\"/>"),
        metronomeNote("eighth", "<metronome-tied type=\"stop\"/>"),
        metronomeNote() + "<metronome-relation>approximately</metronome-relation>" + metronomeNote(),
        metronomeNote() + "<metronome-relation> equals </metronome-relation>" + metronomeNote(),
        metronomeNote() + "<metronome-relation> </metronome-relation>" + metronomeNote(),
        "<beat-unit-dot/><beat-unit>quarter</beat-unit><per-minute>80</per-minute>",
        "<beat-unit>quarter</beat-unit><per-minute>80</per-minute><beat-unit>eighth</beat-unit>",
        "<metronome-note><metronome-dot/></metronome-note>",
        metronomeNote("quarter", "<metronome-tuplet type=\"start\"><actual-notes>3</actual-notes><normal-notes>2</normal-notes></metronome-tuplet>"),
    ]
    for content in invalid {
        let data = metronomeDocument(content, timewise: false)
        let score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: data)
        let declaration = try #require(score.writtenDirections.first)
        #expect(declaration.content.payload == .unsupported("metronome"), "\(content)")
        #expect(declaration.content.resolvedPoint() == nil)
        #expect(score.source?.originalData == data && declaration.sourceElement != nil)
        #expect(score.notes.count == 1)
    }
}



@Test
private func metronomeNestedTupletsAndZeroCountsRemainExplicit() throws {
    func endpoint(_ role: String, _ actual: Int, _ normal: Int) -> String {
        "<metronome-tuplet type=\"\(role)\" show-number=\"both\"><actual-notes>\(actual)</actual-notes><normal-notes>\(normal)</normal-notes></metronome-tuplet>"
    }
    let nested = metronomeNote("quarter", endpoint("start", 5, 4)) +
        metronomeNote("eighth", endpoint("start", 3, 2)) +
        metronomeNote("eighth", endpoint("stop", 3, 2)) +
        metronomeNote("quarter", endpoint("stop", 5, 4))
    let group = try #require(metronomeRhythms(metronomePoint(nested)).first)
    #expect(group.tuplets.map(\.span) == [.init(start: 1, end: 2), .init(start: 0, end: 3)])
    #expect(group.tuplets.map(\.actualNotes) == [3, 5] && group.tuplets.map(\.normalNotes) == [2, 4])
    let zero = try #require(metronomeRhythms(metronomePoint(
        metronomeNote("quarter", endpoint("start", 0, 0)) + metronomeNote("quarter", endpoint("stop", 0, 0)))).first)
    #expect(zero.tuplets.first?.actualNotes == 0 && zero.tuplets.first?.normalNotes == 0)
    let unmatched = nested.replacingOccurrences(of: "<actual-notes>3</actual-notes>", with: "<actual-notes>6</actual-notes>", range: nested.range(of: "<actual-notes>3</actual-notes>"))
    let score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: metronomeDocument(unmatched, timewise: false))
    #expect(score.writtenDirections.first?.content.payload == .unsupported("metronome"))
}

@Test
private func metronomeContainerTextCannotBecomeAnInventedValidRhythm() throws {
    let invalid = [
        "unexpected" + metronomeNote(),
        "<beat-unit>quarter</beat-unit><beat-unit-tied>unexpected<beat-unit>eighth</beat-unit></beat-unit-tied><per-minute>80</per-minute>",
        "<metronome-note>unexpected<metronome-type>eighth</metronome-type></metronome-note>",
        metronomeNote("quarter", "<metronome-tuplet type=\"start\">unexpected<actual-notes>3</actual-notes><normal-notes>2</normal-notes></metronome-tuplet>") +
            metronomeNote("eighth", "<metronome-tuplet type=\"stop\"><actual-notes>3</actual-notes><normal-notes>2</normal-notes></metronome-tuplet>")
    ]
    for content in invalid {
        let data = metronomeDocument(content, timewise: false)
        let score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: data)
        #expect(score.writtenDirections.first?.content.payload == .unsupported("metronome"))
        #expect(score.source?.originalData == data)
    }
    #expect(try metronomePoint("\n\t" + metronomeNote() + "\r ").kind == .tempo)
}

@Test
private func metronomeWrittenRelationshipsDoNotBecomeTempoEvents() throws {
    for (name, content) in metronomeExamples {
        let score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: metronomeDocument(content, timewise: false))
        #expect(score.tempoEvents.isEmpty, "\(name)")
    }
    let simple = try MusicXMLParser(ticksPerQuarter: 3840).parse(data:
        metronomeDocument("<beat-unit>eighth</beat-unit><beat-unit-dot/><per-minute>80</per-minute>", timewise: false))
    #expect(simple.tempoEvents.map(\.quarterBPM) == [60])
}
