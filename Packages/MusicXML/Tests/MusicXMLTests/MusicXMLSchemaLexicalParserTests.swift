import Foundation
@testable import MusicXML
import Testing

private func parserLexicalAttribute(_ value: String) -> String {
    value.replacingOccurrences(of: "&", with: "&amp;")
        .replacingOccurrences(of: "\"", with: "&quot;")
        .replacingOccurrences(of: "\t", with: "&#x9;")
        .replacingOccurrences(of: "\r", with: "&#xD;")
        .replacingOccurrences(of: "\n", with: "&#xA;")
}

private func parserLexicalScore(_ measures: [String], timewise: Bool) throws -> MusicXMLScore {
    let root = timewise ? "score-timewise" : "score-partwise"
    let body = measures.enumerated().map { index, content in
        let inner = timewise ? "<part id=\"P1\">\(content)</part>" : content
        return "<measure number=\"\(index + 1)\">\(inner)</measure>"
    }.joined()
    let xml = "<\(root) version=\"4.0\"><part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
        + (timewise ? body : "<part id=\"P1\">\(body)</part>") + "</\(root)>"
    return try MusicXMLParser(ticksPerQuarter: 3840).parse(data: Data(xml.utf8))
}

private func parserLexicalNote(_ step: String = "C") -> String {
    "<note><pitch><step>\(step)</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type></note>"
}

private let parserLexicalTime = "<attributes><divisions>4</divisions><time><beats>1</beats><beat-type>4</beat-type></time></attributes>"

@Test(arguments: [false, true], [" ", "\t", "\r", "\n", " \t\r\n "])
func schemaLexicalRemainingSourceConsumersKeepRawAndTypedValues(timewise: Bool, padding: String) throws {
    func token(_ value: String) -> String { parserLexicalAttribute(padding + value + padding) }
    let source = try parserLexicalScore(["""
    <attributes><divisions>4</divisions>
    <key><cancel>2</cancel><fifths>0</fifths><key-octave number="\(token("1"))" cancel="\(token("yes"))">4</key-octave></key>
    <time print-object="\(token("no"))"><beats>1</beats><beat-type>4</beat-type></time></attributes>
    <direction><direction-type><symbol>\(token("gClef"))</symbol></direction-type></direction>
    <direction><direction-type><words xml:space="\(token("preserve"))" font-family="  Times&#x9;&#xA;New  Roman ">  A  B  </words></direction-type></direction>
    \(parserLexicalNote())
    """], timewise: timewise)
    let key = try #require(source.keySignatureEvents.first)
    #expect(key.signature.octaves.isEmpty)
    #expect(key.cancellation?.octaves.count == 1 && key.cancellation?.octaves.first?.cancellation == true)
    #expect(key.cancellation?.octaves.first?.cancelToken == padding + "yes" + padding)
    let meter = try #require(source.timeSignatureEvents.first?.meter)
    #expect(!meter.isPrintObjectVisible && meter.printObjectToken == padding + "no" + padding)
    let symbol = try #require(source.writtenDirections.first)
    #expect(symbol.content.resolvedPoint()?.runs == [.symbol("gClef")])
    #expect(symbol.sourceElement?.text == padding + "gClef" + padding)
    let words = try #require(source.writtenDirections.last)
    #expect(words.content.resolvedPoint()?.runs == [.text("  A  B  ")])
    #expect(words.content.style.fontFamilies == ["Times New Roman"])
    #expect(words.sourceElement?.attributes["font-family"] == "  Times\t\nNew  Roman ")
}

@Test(arguments: [false, true], ["\u{00A0}", "\u{2003}", "\u{3000}"])
func schemaLexicalParserDoesNotEraseNonXMLWhitespace(timewise: Bool, padding: String) throws {
    let raw = padding + "no" + padding
    let source = try parserLexicalScore(["""
    <attributes><divisions>4</divisions><time print-object="\(raw)"><beats>1</beats><beat-type>4</beat-type></time></attributes>
    <direction><direction-type><symbol>\(padding)gClef\(padding)</symbol></direction-type></direction>
    \(parserLexicalNote())
    """], timewise: timewise)
    let meter = try #require(source.timeSignatureEvents.first?.meter)
    #expect(meter.isPrintObjectVisible && meter.printObjectToken == raw)
    #expect(meter.style.sourceAttributes.sourceValue(for: "print-object") == raw)
    let symbol = try #require(source.writtenDirections.first)
    // Preserve non-XML whitespace in the source; it is not a legal NMTOKEN glyph name.
    #expect(symbol.content.payload == .unsupported("symbol"))
    #expect(symbol.content.resolvedPoint() == nil)
    #expect(MusicXMLLexical.xmlToken(symbol.sourceElement?.text) == padding + "gClef" + padding)
    #expect(symbol.sourceElement?.text == padding + "gClef" + padding)
}

@Test func schemaLexicalExplicitInvalidEditorialDoesNotResumeInheritedEnclosures() {
    let inherited = MusicXMLEditorial.Annotation(text: "parent", parentheses: true, bracket: true)
    for token in ["", "YES", "\u{00A0}yes\u{00A0}", "invalid"] {
        let local = MusicXMLEditorial.Annotation(text: "local", attributes: ["parentheses": token, "bracket": token])
        let editorial = MusicXMLEditorial(level: local, inheritedLevels: [inherited])
        #expect(editorial.parentheses == nil && editorial.bracket == nil)
        #expect(local.sourceAttributes.sourceValue(for: "parentheses") == token)
    }
    let omitted = MusicXMLEditorial(level: .init(text: "local"), inheritedLevels: [inherited])
    #expect(omitted.parentheses == true && omitted.bracket == true)
    let explicit = MusicXMLEditorial(level: .init(text: "local", attributes: ["parentheses": " \tyes\r\n ", "bracket": " no "]), inheritedLevels: [inherited])
    #expect(explicit.parentheses == true && explicit.bracket == false)
}

@Test(arguments: [false, true], ["", " ", "\t", "\r", "\n", " \t\r\n "])
func schemaLexicalNavigationLabelsAndBooleansShareSourceTraversal(timewise: Bool, padding: String) throws {
    func token(_ value: String) -> String { parserLexicalAttribute(padding + value + padding) }
    for barlineTarget in [false, true] {
        let target = barlineTarget
            ? "<barline location=\"left\" segno=\"\(token("S\t \nA"))\"><segno/></barline>"
            : "<sound segno=\"\(token("S\t \nA"))\"/>"
        let source = try parserLexicalScore([
            parserLexicalTime + parserLexicalNote("C"),
            target + parserLexicalNote("D") + "<sound tocoda=\"\(token("C A"))\"/>",
            parserLexicalNote("E") + "<sound dalsegno=\"S A\"/>",
            parserLexicalNote("F"),
            "<barline location=\"left\" coda=\"C&#x9; &#xA;A\"><coda/></barline>" + parserLexicalNote("G") + "<sound fine=\"\(token("yes"))\"/>",
            parserLexicalNote("A")
        ], timewise: timewise)
        let result = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
        #expect(result.approximationReason == nil)
        #expect(result.score.measures.map(\.sourceMeasureNumberToken) == ["1", "2", "3", "2", "5"])
        #expect(result.score.notes.compactMap(\.writtenPitch?.step) == ["C", "D", "E", "D", "G"])
        #expect(source.soundDirectives.last?.fineToken == padding + "yes" + padding)
        if barlineTarget {
            #expect(source.writtenBarlines.first?.sourceElement?.attributes["segno"] == padding + "S\t \nA" + padding)
        } else {
            #expect(source.soundDirectives.first?.segno == padding + "S\t \nA" + padding)
        }
    }
    for afterJump in ["no", "yes"] {
        let source = try parserLexicalScore([
            parserLexicalTime + parserLexicalNote("C"),
            "<sound forward-repeat=\"\(token("yes"))\"/>" + parserLexicalNote("D"),
            parserLexicalNote("E") + "<barline><repeat direction=\"backward\" after-jump=\"\(token(afterJump))\"/></barline>",
            parserLexicalNote("F") + "<sound dacapo=\"\(token("yes"))\"/>",
            parserLexicalNote("G") + "<sound fine=\"\(token("yes"))\"/>"
        ], timewise: timewise)
        let result = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
        #expect(result.approximationReason == nil)
        // Explicit after-jump avoids conflating the lexical case with the default repeat policy.
        let returned = afterJump == "yes" ? ["1", "2", "3", "2", "3", "4", "5"] : ["1", "2", "3", "4", "5"]
        #expect(result.score.measures.map(\.sourceMeasureNumberToken) == ["1", "2", "3", "2", "3", "4"] + returned)
    }
}

@Test(arguments: [false, true], [" \t\r\n ", "\u{00A0}"])
func schemaLexicalWrittenTreeDefersNormalizationToItsDeclaredTypes(timewise: Bool, padding: String) throws {
    let valid = padding == " \t\r\n "
    func token(_ value: String) -> String { parserLexicalAttribute(padding + value + padding) }
    let source = try parserLexicalScore(["""
    <attributes><divisions>4</divisions><staves>\(token("2"))</staves>
    <staff-details number="1"><staff-lines>\(token("5"))</staff-lines><staff-size>\(token("80"))</staff-size></staff-details></attributes>
    <print><measure-numbering>\(token("system"))</measure-numbering>
    <part-name-display><display-text>  Piano  Duo  </display-text></part-name-display></print>
    \(parserLexicalNote())
    """], timewise: timewise)
    let staves = try #require(source.writtenAttributes.first { $0.sourceElement?.name == "staves" })
    #expect(staves.sourceElement?.text == padding + "2" + padding)
    #expect(staves.content == .staves(valid ? 2 : nil))
    let staff = try #require(source.writtenAttributes.first { $0.sourceElement?.name == "staff-details" })
    #expect(staff.sourceElement?.children.map(\.text) == [padding + "5" + padding, padding + "80" + padding])
    if case let .staffDetails(details) = staff.content {
        #expect(details.changes == (valid ? [.lineCount(5), .size(percent: 80, notationPercent: nil)] : []))
    } else { Issue.record("Expected typed staff details") }
    let printed = try #require(source.writtenAttributes.first { $0.sourceElement?.name == "print" })
    #expect(printed.sourceElement?.children.first?.text == padding + "system" + padding)
    if case let .print(instruction) = printed.content {
        #expect(instruction.numbering?.frequency == (valid ? .system : nil))
        // display-text derives from xs:string: neither trim nor collapse belongs to its source value.
        #expect(instruction.name?.runs.first?.text == "  Piano  Duo  ")
    } else { Issue.record("Expected typed print instruction") }
}
