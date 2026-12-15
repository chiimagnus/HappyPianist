import Foundation
import MusicXML
import Testing

@Test(arguments: [false, true])
private func technicalSignSDKRetainsKindsRawValuesAndExistingIdentities(timewise: Bool) throws {
    let cases: [(String, MusicXMLTechnicalSign)] = [
        ("<fingernails/>", .fingernails), ("<snap-pizzicato/>", .snapPizzicato),
        ("<open-string/>", .openString), ("<string>1</string>", .stringNumber("1")),
        ("<string>12</string>", .stringNumber("12")), ("<string>14</string>", .stringNumber("14")),
        ("<string>88</string>", .stringNumber("88")),
        ("<string> &#x9;+00019&#xD;&#xA; </string>", .stringNumber("19")),
        ("<string>18446744073709551616</string>", .stringNumber("18446744073709551616")),
        ("<stopped/>", .stopped(smuflName: nil)),
        ("<stopped smufl=\" guitarClosePedal \"/>", .stopped(smuflName: "guitarClosePedal")),
        ("<open/>", .open(smuflName: nil)),
        ("<open smufl=\" &#x9;guitarOpenPedal&#xA; \"/>", .open(smuflName: "guitarOpenPedal")),
        ("<half-muted/>", .halfMuted(smuflName: nil)),
        ("<half-muted smufl=\"guitarHalfOpenPedal\"/>", .halfMuted(smuflName: "guitarHalfOpenPedal")),
        ("<open smufl=\"ca01UnavailableGlyph\"/>", .open(smuflName: "ca01UnavailableGlyph"))
    ]
    let signs = cases.map(\.0).joined()
    let technical = "<fingering>2</fingering>" + signs
    let xml = TechnicalSDKFixture.document(TechnicalSDKFixture.note(technical)
        + TechnicalSDKFixture.note(), timewise: timewise)
    let baselineXML = xml.replacingOccurrences(of: signs, with: "")
    try TechnicalSDKFixture.save(xml, "typed-kinds-\(timewise)")
    let score = try MusicXMLParser(ticksPerQuarter: 480).parse(data: Data(xml.utf8))
    let baseline = try MusicXMLParser(ticksPerQuarter: 480).parse(data: Data(baselineXML.utf8))
    let note = try #require(score.notes.first), old = try #require(baseline.notes.first)
    let declarations = note.performanceNotations.filter { $0.kind == .other }
    #expect(declarations.compactMap { $0.pointContent?.runs.first } == cases.map { .technicalSign($0.1) })
    #expect(declarations.count == cases.count)
    #expect(Set(declarations.compactMap(\.sourceID)).count == cases.count)
    #expect(declarations.allSatisfy { $0.pointElement != nil && $0.pointContent?.horizontalOrigin == .musicalPosition })
    #expect(declarations[7].pointElement?.text == " \t+00019\r\n ")
    #expect(declarations[7].textToken == " \t+00019\r\n ")
    #expect(declarations[12].sourceAttributes.sourceValue(for: "smufl") == " \tguitarOpenPedal\n ")
    #expect(note.fingerings.map(\.sourceID) == old.fingerings.map(\.sourceID))
    #expect(note.performanceNotations.filter { $0.kind != .other }.map(\.sourceID) == old.performanceNotations.map(\.sourceID))
    #expect(score.notes.map(\.sourceID) == baseline.notes.map(\.sourceID))
    #expect(score.notes[1].performanceNotations.filter { $0.kind == .other }.isEmpty)
    #expect(score.tempoEvents == baseline.tempoEvents && score.pedalEvents == baseline.pedalEvents)
    #expect(score.source?.originalData == Data(xml.utf8))
}

@Test(arguments: [false, true])
private func technicalSignSDKRejectsInvalidDeclarationsAndRecovers(timewise: Bool) throws {
    let bad = [
        "<fingernails> </fingernails>", "<snap-pizzicato>&#x9;</snap-pizzicato>",
        "<open-string>&#xD;</open-string>", "<stopped>&#xA;</stopped>",
        "<open> </open>", "<half-muted>&#xA0;</half-muted>",
        "<fingernails smufl=\"pluckedWithFingernails\"/>",
        "<snap-pizzicato smufl=\"pluckedSnapPizzicatoAbove\"/>",
        "<open-string smufl=\"fingering0\"/>", "<string smufl=\"guitarString1\">1</string>",
        "<stopped placement=\"ABOVE\"/>", "<open placement=\"&#xA0;above\"/>",
        "<half-muted smufl=\"\"/>", "<open smufl=\"bad name\"/>",
        "<stopped smufl=\"&#xA0;brassMuteClosed\"/>", "<half-muted smufl=\"U+E5E9\"/>",
        "<string/>", "<string>0</string>", "<string>-1</string>", "<string>1.5</string>",
        "<string>1e2</string>", "<string>&#xA0;1</string>", "<string>１</string>", "<string>+ 1</string>",
        "<open><unknown/></open>"
    ]
    for (index, declaration) in bad.enumerated() {
        let xml = TechnicalSDKFixture.document(TechnicalSDKFixture.note(declaration + "<open-string/>"), timewise: timewise)
        try TechnicalSDKFixture.save(xml, "invalid-\(index)-\(timewise)")
        let score = try MusicXMLParser(ticksPerQuarter: 480).parse(data: Data(xml.utf8))
        let values = try #require(score.notes.first?.performanceNotations.filter { $0.kind == .other })
        #expect(values.count == 2)
        #expect(values[0].pointElement != nil && values[0].pointContent == nil)
        #expect(values[1].pointContent?.runs == [.technicalSign(.openString)])
        #expect(values[0].sourceID != values[1].sourceID)
        #expect(score.source?.originalData == Data(xml.utf8))
    }
}

@Test(arguments: [false, true])
private func technicalSignSDKUsesXMLPlacementAndNotationEditorial(timewise: Bool) throws {
    let notations = """
    <notations><level parentheses="yes">first editor</level>
    <technical><snap-pizzicato placement=" &#x9;below&#xA; " color="#FF0000" default-x="12" default-y="-30"/></technical></notations>
    <notations print-object="no"><level reference="yes" bracket="yes">second editor</level>
    <technical><open-string/></technical></notations>
    """
    let note = TechnicalSDKFixture.note().replacingOccurrences(of: "<notations><technical></technical><ornaments><mordent/></ornaments></notations>", with: notations)
    let xml = TechnicalSDKFixture.document(note + TechnicalSDKFixture.note("<fingernails/>"), timewise: timewise)
    try TechnicalSDKFixture.save(xml, "editorial-\(timewise)")
    let score = try MusicXMLParser(ticksPerQuarter: 480).parse(data: Data(xml.utf8))
    let first = try #require(score.notes.first)
    #expect(first.performanceNotations.count == 2)
    let snap = first.performanceNotations[0], hidden = first.performanceNotations[1]
    #expect(snap.placement == .below && snap.line.style.position.defaultX == 12 && snap.line.style.position.defaultY == -30)
    #expect(snap.sourceAttributes.sourceValue(for: "placement") == " \tbelow\n ")
    #expect(snap.editorial?.isReference == false && hidden.editorial?.isReference == true)
    #expect(snap.isPrintObjectVisible && !hidden.isPrintObjectVisible)
    #expect(score.notes[1].performanceNotations.first?.isPrintObjectVisible == true)
}

@Test(arguments: [false, true])
private func technicalSignSDKUsesSharedGlyphLexicalRules(timewise: Bool) throws {
    let contexts = ["other-technical", "other-notation", "arrow", "other-direction",
                    "symbol", "note-dynamics", "direction-dynamics"]
    for context in contexts {
        let known = context == "arrow" ? "arrowBlackUp"
            : context.hasSuffix("dynamics") ? "dynamicForte" : "fingering0"
        let names: [(xml: String, raw: String, normalized: String?)] = [
            (" &#x9;\(known)&#xA; ", " \t\(known)\n ", known),
            ("ca01UnavailableGlyph", "ca01UnavailableGlyph", "ca01UnavailableGlyph"),
            ("bad name", "bad name", nil), ("#", "#", nil)
        ]
        for (index, name) in names.enumerated() {
            let element: String
            let body: String
            let isDirection = ["other-direction", "symbol", "direction-dynamics"].contains(context)
            switch context {
            case "arrow":
                element = "<arrow smufl=\"\(name.xml)\"><arrow-direction>up</arrow-direction></arrow>"
                body = TechnicalSDKFixture.note(element)
            case "other-notation":
                element = "<other-notation type=\"single\" smufl=\"\(name.xml)\"/>"
                body = TechnicalSDKFixture.note().replacingOccurrences(of: "<technical></technical>", with: element)
            case "note-dynamics", "direction-dynamics":
                element = "<dynamics><other-dynamics smufl=\"\(name.xml)\"/></dynamics>"
                body = isDirection
                    ? "<direction><direction-type>\(element)</direction-type></direction>" + TechnicalSDKFixture.note()
                    : TechnicalSDKFixture.note().replacingOccurrences(of: "<technical></technical>", with: element)
            case "symbol":
                element = "<symbol>\(name.xml)</symbol>"
                body = "<direction><direction-type>\(element)</direction-type></direction>" + TechnicalSDKFixture.note()
            case "other-direction":
                element = "<other-direction smufl=\"\(name.xml)\"/>"
                body = "<direction><direction-type>\(element)</direction-type></direction>" + TechnicalSDKFixture.note()
            default:
                element = "<other-technical smufl=\"\(name.xml)\"/>"
                body = TechnicalSDKFixture.note(element)
            }
            let xml = TechnicalSDKFixture.document(body, timewise: timewise)
            try TechnicalSDKFixture.save(xml, "glyph-lexical-\(context)-\(index)-\(timewise)")
            let score = try MusicXMLParser(ticksPerQuarter: 480).parse(data: Data(xml.utf8))
            let point: MusicXMLPointContent?
            let raw: MusicXMLWrittenElement
            if isDirection {
                let declaration = try #require(score.writtenDirections.first)
                point = declaration.content.resolvedPoint()
                raw = try #require(declaration.sourceElement)
            } else {
                let declaration = try #require(score.notes.first?.performanceNotations.first { $0.pointElement != nil })
                point = declaration.pointContent
                raw = try #require(declaration.pointElement)
                #expect(declaration.sourceID != nil)
            }
            if context == "symbol" {
                #expect(raw.text == name.raw)
            } else {
                let glyphOwner = context.hasSuffix("dynamics") ? try #require(raw.children.first) : raw
                #expect(glyphOwner.attributes["smufl"] == name.raw)
            }
            if let normalized = name.normalized {
                let value = try #require(point)
                if context == "arrow" {
                    guard case let .technicalArrow(arrow) = value.runs.first else {
                        Issue.record("The arrow must retain its typed shape."); continue
                    }
                    #expect(arrow.smuflName == normalized)
                } else {
                    #expect(value.runs == [.symbol(normalized)])
                }
            } else {
                #expect(point == nil, "An invalid NMTOKEN is not a font availability query: \(context).")
            }
            #expect(score.source?.originalData == Data(xml.utf8))
        }
    }
}

private enum TechnicalSDKFixture {
    static func document(_ body: String, timewise: Bool) -> String {
        let root = timewise ? "score-timewise" : "score-partwise"
        let contents = "<attributes><divisions>1</divisions><staves>2</staves><clef number=\"1\"><sign>G</sign><line>2</line></clef><clef number=\"2\"><sign>F</sign><line>4</line></clef></attributes>" + body
        let part = timewise
            ? "<measure number=\"1\"><part id=\"P1\">\(contents)</part></measure>"
            : "<part id=\"P1\"><measure number=\"1\">\(contents)</measure></part>"
        return "<\(root) version=\"4.0\"><work><work-title>Inside-piano signs; full-length string numbers are independent of keyboard fingers.</work-title></work><part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>\(part)</\(root)>"
    }
    static func note(_ signs: String = "") -> String {
        "<note><pitch><step>C</step><octave>8</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff>"
            + "<notations><technical>\(signs)</technical><ornaments><mordent/></ornaments></notations></note>"
    }
    static func save(_ xml: String, _ name: String) throws {
        guard let directory = ProcessInfo.processInfo.environment["MUSICXML_TECHNICAL_EVIDENCE"] else { return }
        let url = URL(fileURLWithPath: directory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try Data(xml.utf8).write(to: url.appendingPathComponent(name + ".musicxml"))
    }
}
