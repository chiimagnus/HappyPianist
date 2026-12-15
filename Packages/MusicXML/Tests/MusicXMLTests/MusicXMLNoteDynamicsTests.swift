import Foundation
import MusicXML
import Testing

private enum SDKNoteDynamicsFixture {
    static let tokens = "p pp ppp pppp ppppp pppppp f ff fff ffff fffff ffffff mp mf sf sfp sfpp fp rf rfz sfz sffz fz n pf sfzp".split(separator: " ").map(String.init)

    static func document(_ content: String, timewise: Bool, divisions: Int = 3, beats: Int = 1) -> String {
        let root = timewise ? "score-timewise" : "score-partwise"
        let inner = """
        <attributes><divisions>\(divisions)</divisions><time><beats>\(beats)</beats><beat-type>4</beat-type></time><staves>2</staves>
        <clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>\(content)
        """
        let body = timewise
            ? "<measure number=\"1\"><part id=\"P1\">\(inner)</part></measure>"
            : "<part id=\"P1\"><measure number=\"1\">\(inner)</measure></part>"
        return "<\(root) version=\"4.0\"><part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>\(body)</\(root)>"
    }

    static func note(_ notations: String, staff: Int = 1, voice: Int = 1, duration: Int = 3) -> String {
        """
        <note><pitch><step>C</step><octave>\(staff == 1 ? 5 : 3)</octave></pitch><duration>\(duration)</duration>
        <voice>\(voice)</voice><type>quarter</type><staff>\(staff)</staff>\(notations)</note>
        """
    }

    static func layered(include: Bool, timewise: Bool) -> String {
        let first = include ? """
        <dynamics id="d0" placement=" &#x9;above&#xA; " default-x="12.5" default-y="20" relative-x="-2" relative-y="3" color="#FF0000" font-family="Times New Roman" font-size="18" font-style="italic" font-weight="bold" halign="left" valign="baseline" underline="2" overline="1" line-through="1" enclosure="rectangle"><sf/><mp/><other-dynamics>  sempre  </other-dynamics></dynamics>
        """ : ""
        let second = include ? "<dynamics id=\"d1\"><other-dynamics smufl=\" dynamicSforzatoPiano \"/></dynamics>" : ""
        let hidden = include ? "<dynamics id=\"d2\" placement=\"below\"><pp/></dynamics>" : ""
        let empty = include ? "<dynamics id=\"d3\"/>" : ""
        let notations = """
        <notations><footnote>critical</footnote><level parentheses="yes">A</level>\(first)<ornaments><mordent/></ornaments>\(second)</notations>
        <notations print-object=" no "><level>Hidden</level>\(hidden)</notations>
        <notations print-object=" yes "><level parentheses="no" bracket="yes">Restored</level>\(empty)</notations>
        """
        let direction = """
        <direction placement="below"><direction-type><dynamics placement="above"><mf/></dynamics></direction-type><voice>2</voice><staff>2</staff></direction>
        """
        return document(direction + note(notations, staff: 2, voice: 2), timewise: timewise)
    }
}

@Test(arguments: [false, true])
private func noteDynamicsSDKPreservesEveryLetterAndOriginalEncoding(timewise: Bool) throws {
    let body = SDKNoteDynamicsFixture.tokens.enumerated().map { index, token in
        SDKNoteDynamicsFixture.note("<notations><dynamics id=\"d\(index)\" placement=\"below\"><\(token)/></dynamics></notations>",
            staff: index.isMultiple(of: 2) ? 1 : 2, voice: index + 1)
    }.joined()
    let xml = SDKNoteDynamicsFixture.document(body, timewise: timewise, beats: SDKNoteDynamicsFixture.tokens.count)
    for encoding in [String.Encoding.utf8, .utf16] {
        let data = try #require(xml.data(using: encoding))
        let score = try MusicXMLParser(ticksPerQuarter: 480).parse(data: data)
        #expect(score.source?.originalData == data)
        #expect(score.notes.count == SDKNoteDynamicsFixture.tokens.count)
        #expect(score.dynamicEvents.isEmpty && score.writtenDirections.isEmpty)
        for (index, token) in SDKNoteDynamicsFixture.tokens.enumerated() {
            let note = score.notes[index]
            let declaration = try #require(note.performanceNotations.first)
            #expect(declaration.kind == .dynamics && declaration.rawElementToken == "dynamics")
            #expect(declaration.sourceID?.sourceNoteID == note.sourceID)
            #expect(declaration.sourceID?.sourceOrdinal == 0)
            #expect(declaration.sourceAttributes.sourceValue(for: "id") == "d\(index)")
            #expect(declaration.pointElement?.children.map(\.name) == [token])
            #expect(declaration.pointContent?.runs == [.dynamic(token)])
            #expect(declaration.pointContent?.horizontalOrigin == .musicalPosition)
            #expect(declaration.pointContent?.text == token && declaration.placement == .below)
            #expect(note.staff == (index.isMultiple(of: 2) ? 1 : 2) && note.voice == index + 1)
            #expect(note.tick == index * 480 && note.durationTicks == 480)
        }
    }
}

@Test(arguments: [false, true])
private func noteDynamicsSDKKeepsLayerVisibilityRawTextAndExistingNotationIDs(timewise: Bool) throws {
    let parser = MusicXMLParser(ticksPerQuarter: 480)
    let score = try parser.parse(data: Data(SDKNoteDynamicsFixture.layered(include: true, timewise: timewise).utf8))
    let absent = try parser.parse(data: Data(SDKNoteDynamicsFixture.layered(include: false, timewise: timewise).utf8))
    let note = try #require(score.notes.first)
    let declarations = note.performanceNotations.filter { $0.kind == .dynamics }
    #expect(declarations.count == 4)
    #expect(declarations.compactMap { $0.sourceID?.sourceOrdinal } == [1, 2, 3, 4])
    #expect(declarations.allSatisfy { $0.sourceID?.sourceNoteID == note.sourceID })
    #expect(declarations.map(\.isPrintObjectVisible) == [true, true, false, true])
    #expect(declarations.map { $0.editorial?.level?.text } == ["A", "A", "Hidden", "Restored"])
    #expect(declarations[0].editorial?.footnote?.text == "critical")
    #expect(declarations[0].editorial?.parentheses == true)
    #expect(declarations[3].editorial?.parentheses == false && declarations[3].editorial?.bracket == true)
    #expect(declarations[0].pointContent?.runs == [.dynamic("sf"), .dynamic("mp"), .text("  sempre  ")])
    #expect(declarations[0].pointContent?.text == "sfmp  sempre  ")
    #expect(declarations[0].pointElement?.children.last?.text == "  sempre  ")
    #expect(declarations[1].pointContent?.runs == [.symbol("dynamicSforzatoPiano")])
    #expect(declarations[1].pointElement?.children.first?.attributes["smufl"] == " dynamicSforzatoPiano ")
    #expect(declarations[3].pointContent?.runs == [] && declarations[3].pointElement?.children == [])
    let first = declarations[0]
    #expect(first.placement == .above && first.placementToken == " \tabove\n ")
    #expect(first.sourceAttributes.sourceValue(for: "placement") == " \tabove\n ")
    #expect(first.line.style.position == .init(defaultX: 12.5, defaultY: 20, relativeX: -2, relativeY: 3))
    #expect(first.line.style.fontFamilies == ["Times New Roman"] && first.line.style.fontSize == .points(18))
    #expect(first.line.style.fontStyle == .italic && first.line.style.fontWeight == .bold)
    #expect(first.line.style.color == 0xFFFF0000 && first.line.style.enclosure == .rectangle)
    #expect(first.line.style.underline == 2 && first.line.style.overline == 1 && first.line.style.lineThrough == 1)
    #expect(score.dynamicEvents == absent.dynamicEvents)
    #expect(score.writtenDirections == absent.writtenDirections)
    #expect(score.writtenDirections.first?.placement == .below)
    #expect(note.performanceNotations.filter { $0.kind != .dynamics } == absent.notes.first?.performanceNotations)
    #expect(note.sourceID == absent.notes.first?.sourceID)
}

@Test
private func noteDynamicsSDKDistinguishesInvalidPlacementAndFreeText() throws {
    for token in ["ABOVE", "\u{00A0}above\u{00A0}"] {
        let xml = SDKNoteDynamicsFixture.document(SDKNoteDynamicsFixture.note("""
        <notations><dynamics placement="\(token)"><other-dynamics>  f\u{00A0} </other-dynamics></dynamics></notations>
        """), timewise: false)
        let note = try #require(MusicXMLParser(ticksPerQuarter: 480).parse(data: Data(xml.utf8)).notes.first)
        let declaration = try #require(note.performanceNotations.first)
        #expect(declaration.placement == nil && declaration.placementToken == token)
        #expect(declaration.sourceAttributes.sourceValue(for: "placement") == token)
        #expect(declaration.pointContent?.runs == [.text("  f\u{00A0} ")])
    }
    let point = MusicXMLPointContent(kind: .dynamic, text: "p", runs: [.dynamic("p")])
    let notation = MusicXMLPerformanceNotation(kind: .dynamics, pointContent: point)
    #expect(notation.pointContent == point && notation.sourceID == nil && notation.pointElement == nil)
    #expect(point.horizontalOrigin == .musicalPosition)
}

@Test(arguments: [false, true])
private func noteDynamicsSDKDefinesEachMixedDirectionOrigin(timewise: Bool) throws {
    let elements: [(String, String, MusicXMLPointContent.HorizontalOrigin)] = [
        ("words", "<words default-x=\"0\">dolce</words>", .measureBoundary),
        ("rehearsal", "<rehearsal default-x=\"0\">A</rehearsal>", .measureBoundary),
        ("metronome", "<metronome default-x=\"0\"><beat-unit>quarter</beat-unit><per-minute>80</per-minute></metronome>", .measureBoundary),
        ("dynamics", "<dynamics default-x=\"0\"><sf/><mp/></dynamics>", .musicalPosition),
        ("segno", "<segno default-x=\"0\"/>", .musicalPosition),
        ("coda", "<coda default-x=\"0\"/>", .musicalPosition),
        ("symbol", "<symbol default-x=\"0\">codaSquare</symbol>", .musicalPosition)
    ]
    let direction = "<direction>" + elements.map { "<direction-type>\($0.1)</direction-type>" }.joined()
        + "<staff>1</staff></direction>"
    let xml = SDKNoteDynamicsFixture.document(direction + SDKNoteDynamicsFixture.note(""), timewise: timewise)
    let data = Data(xml.utf8)
    let score = try MusicXMLParser(ticksPerQuarter: 480).parse(data: data)
    #expect(score.source?.originalData == data)
    #expect(score.writtenDirections.count == elements.count)
    #expect(score.writtenDirections.compactMap { $0.sourceElement?.name } == elements.map(\.0))
    for (declaration, expected) in zip(score.writtenDirections, elements) {
        let point = try #require(declaration.content.resolvedPoint())
        #expect(point.horizontalOrigin == expected.2)
        #expect(declaration.sourceElement?.attributes["default-x"] == "0")
        #expect(declaration.content.style.position.defaultX == 0)
        guard case let .point(stored) = declaration.content.payload else {
            Issue.record("A decoded point must retain its format-owned origin")
            continue
        }
        #expect(point == stored)
    }
    #expect(MusicXMLPointContent(kind: .symbol, text: "coda", runs: [.symbol("coda")]).horizontalOrigin == .measureBoundary)
    #expect(MusicXMLPointContent(kind: .symbol, text: "coda", runs: [.symbol("coda")],
        horizontalOrigin: .musicalPosition).horizontalOrigin == .musicalPosition)
}
