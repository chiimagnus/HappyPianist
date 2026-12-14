import Foundation
import MusicXML
import Testing

private func identityEvidence(_ data: Data, name: String) throws {
    guard let directory = ProcessInfo.processInfo.environment["MUSICXML_LEXICAL_EVIDENCE_DIR"] else { return }
    let url = URL(fileURLWithPath: directory, isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    try data.write(to: url.appendingPathComponent(name + ".musicxml"), options: .atomic)
}

private func identityDocument(timewise: Bool, tokenPadding: Bool, invalidReference: Bool = false) -> Data {
    func token(_ value: String) -> String { tokenPadding ? " &#x9;&#xD;&#xA;" + value + "&#xA;&#xD;&#x9; " : value }
    let headerID = token("P1")
    let instrumentID = token("P1-I1")
    let firstID = invalidReference ? "\u{00A0}P1\u{00A0}" : tokenPadding ? "&#xD;P1&#x9;" : "P1"
    let secondID = invalidReference ? "\u{00A0}P1\u{00A0}" : tokenPadding ? " P1 " : "P1"
    let headers = """
    <part-list><score-part id="\(headerID)"><part-name>Piano  Duo</part-name>
    <score-instrument id="\(instrumentID)"><instrument-name>Piano  Two</instrument-name></score-instrument>
    <midi-instrument id="\(tokenPadding ? " P1-I1 " : "P1-I1")"><midi-channel>1</midi-channel><midi-program>1</midi-program></midi-instrument>
    </score-part></part-list>
    """
    let first = """
    <attributes><divisions>4</divisions><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves>
    <clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><voice>1</voice><type>quarter</type><staff>1</staff><notations><slur type="\(token("start"))" number="\(token("2"))" placement="\(token("above"))"/></notations></note>
    <backup><duration>4</duration></backup>
    <note><pitch><step>C</step><octave>3</octave></pitch><duration>4</duration><voice>2</voice><type>quarter</type><staff>2</staff></note>
    """
    let second = """
    <note><pitch><step>D</step><octave>4</octave></pitch><duration>4</duration><voice>1</voice><type>quarter</type><staff>1</staff><notations><slur type="\(token("stop"))" number="2"/></notations></note>
    <backup><duration>4</duration></backup>
    <note><pitch><step>D</step><octave>3</octave></pitch><duration>4</duration><voice>2</voice><type>quarter</type><staff>2</staff></note>
    <barline location="\(token("right"))"><repeat direction="\(token("backward"))" times="2"/></barline>
    """
    let xml: String
    if timewise {
        xml = "<score-timewise version=\"4.0\">\(headers)<measure number=\"1\"><part id=\"\(firstID)\">\(first)</part></measure><measure number=\"2\"><part id=\"\(secondID)\">\(second)</part></measure></score-timewise>"
    } else {
        xml = "<score-partwise version=\"4.0\">\(headers)<part id=\"\(firstID)\"><measure number=\"1\">\(first)</measure><measure number=\"2\">\(second)</measure></part></score-partwise>"
    }
    return Data(xml.utf8)
}

@Test(arguments: [false, true], [false, true])
func schemaLexicalIDREFAndNumberAssociationSurvivesTwoMeasuresAndRepeat(timewise: Bool, tokenPadding: Bool) throws {
    let data = identityDocument(timewise: timewise, tokenPadding: tokenPadding)
    try identityEvidence(data, name: "valid-identity-\(timewise ? "timewise" : "partwise")-\(tokenPadding ? "padded" : "canonical")")
    let score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: data)
    #expect(score.partMetadata.map(\.partID) == ["P1"])
    #expect(score.partMetadata.first?.scoreInstruments.map(\.id) == ["P1-I1"])
    #expect(score.partMetadata.first?.midiInstruments.map(\.id) == ["P1-I1"])
    #expect(score.partMetadata.first?.name == "Piano  Duo")
    #expect(score.partMetadata.first?.scoreInstruments.first?.name == "Piano  Two")
    #expect(score.notes.count == 4 && score.measures.count == 2)
    #expect(score.notes.map(\.sourceID?.partID) == ["P1", "P1", "P1", "P1"])
    #expect(score.notes.map(\.sourceID?.sourceMeasureIndex) == [1, 1, 2, 2])
    #expect(MusicXMLCurvePairing(notes: score.notes).spans.count == 1)
    #expect(score.repeatDirectives.count == 1)
    let expanded = MusicXMLStructureExpander().expandStructureIfPossible(score: score)
    #expect(expanded.didExpand && expanded.score.notes.count == 8)
    #expect(expanded.score.notes.map(\.sourceID) == score.notes.map(\.sourceID) + score.notes.map(\.sourceID))
    // This API owns unique written-source spans; occurrence binding is covered in the notation integration suite.
    #expect(MusicXMLCurvePairing(notes: expanded.score.notes) == MusicXMLCurvePairing(notes: score.notes))
    #expect(score.source?.originalData == data && expanded.score.source?.originalData == data)
}

@Test(arguments: [false, true])
func schemaLexicalNonXMLWhitespaceDoesNotAliasAnIDREF(timewise: Bool) throws {
    let data = identityDocument(timewise: timewise, tokenPadding: false, invalidReference: true)
    try identityEvidence(data, name: "invalid-nbsp-idref-\(timewise ? "timewise" : "partwise")")
    do {
        _ = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: data)
        Issue.record("NBSP in an IDREF must not be trimmed into the declared P1 identity")
    } catch let error as MusicXMLParserError {
        if case .invalidPartMetadata = error { } else { Issue.record("Expected metadata identity error, got \(error)") }
    }
}
