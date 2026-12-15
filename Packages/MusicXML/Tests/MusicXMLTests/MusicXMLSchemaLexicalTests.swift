import Foundation
import MusicXML
import Testing

private let lexicalXMLWhitespace = [" ", "\t", "\r", "\n", " \t\r\n "]

private func lexicalAttribute(_ value: String) -> String {
    value.replacingOccurrences(of: "&", with: "&amp;")
        .replacingOccurrences(of: "\"", with: "&quot;")
        .replacingOccurrences(of: "\t", with: "&#x9;")
        .replacingOccurrences(of: "\r", with: "&#xD;")
        .replacingOccurrences(of: "\n", with: "&#xA;")
}

private func lexicalNotationDocument(timewise: Bool, staff: Int, padding: String) -> Data {
    func token(_ value: String) -> String { lexicalAttribute(padding + value + padding) }
    let otherStaff = staff == 1 ? 2 : 1
    let body = """
    <attributes><divisions>4</divisions><key><fifths>0</fifths></key><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><voice>1</voice><type>quarter</type><staff>\(staff)</staff><notations><ornaments><mordent long="\(token("yes"))" approach="\(token("above"))" departure="\(token("below"))" color="#FF0000"/></ornaments></notations></note>
    <note><pitch><step>D</step><octave>4</octave></pitch><duration>4</duration><voice>1</voice><type>quarter</type><staff>\(staff)</staff><notations><ornaments><turn slash="\(token("yes"))" color="#FF0000"/></ornaments></notations></note>
    <note><pitch><step>E</step><octave>4</octave></pitch><duration>4</duration><voice>1</voice><type>quarter</type><staff>\(staff)</staff><notations><articulations><strong-accent type="\(token("down"))" color="#FF0000"/></articulations></notations></note>
    <note><pitch><step>F</step><octave>4</octave></pitch><duration>4</duration><voice>1</voice><type>quarter</type><staff>\(staff)</staff><notations print-object="\(token("no"))"><articulations><accent color="#FF0000"/></articulations></notations></note>
    <backup><duration>16</duration></backup><note><pitch><step>C</step><octave>3</octave></pitch><duration>16</duration><voice>2</voice><type>whole</type><staff>\(otherStaff)</staff></note>
    """
    let partList = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name><score-instrument id=\"P1-I1\"><instrument-name>Piano</instrument-name></score-instrument></score-part></part-list>"
    let xml: String
    if timewise {
        xml = "<score-timewise version=\"4.0\">\(partList)<measure number=\"1\"><part id=\"P1\">\(body)</part></measure></score-timewise>"
    } else {
        xml = "<score-partwise version=\"4.0\">\(partList)<part id=\"P1\"><measure number=\"1\">\(body)</measure></part></score-partwise>"
    }
    return Data(xml.utf8)
}

private func requireLexicalNotationFacts(_ data: Data, padding: String) throws -> MusicXMLScore {
    let score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: data)
    #expect(score.notes.count == 5)
    let mordent = try #require(score.notes[0].performanceNotations.first)
    #expect(mordent.ornament == .mordent(isInverted: false, isLong: true, approach: .above, departure: .below))
    #expect(mordent.sourceAttributes.sourceValue(for: "long") == padding + "yes" + padding)
    #expect(mordent.sourceAttributes.sourceValue(for: "approach") == padding + "above" + padding)
    let turn = try #require(score.notes[1].performanceNotations.first)
    #expect(turn.ornament == .turn(isInverted: false, isSlashed: true, isDelayed: false))
    #expect(turn.sourceAttributes.sourceValue(for: "slash") == padding + "yes" + padding)
    let accent = try #require(score.notes[2].appearance.articulationAppearances.first)
    #expect(accent.writtenArticulation == .strongAccentDown)
    #expect(accent.style.sourceAttributes.sourceValue(for: "type") == padding + "down" + padding)
    let hidden = try #require(score.notes[3].appearance.articulationAppearances.first)
    #expect(hidden.writtenArticulation == .accent)
    #expect(!hidden.isPrintObjectVisible)
    #expect(score.source?.originalData == data)
    return score
}

@Test(arguments: [false, true], [1, 2])
func schemaLexicalCanonicalNotationControls(timewise: Bool, staff: Int) throws {
    _ = try requireLexicalNotationFacts(lexicalNotationDocument(timewise: timewise, staff: staff, padding: ""), padding: "")
}

@Test(arguments: [false, true], [1, 2])
func schemaLexicalXMLWhitespacePreservesWrittenNotation(timewise: Bool, staff: Int) throws {
    let canonical = try requireLexicalNotationFacts(lexicalNotationDocument(timewise: timewise, staff: staff, padding: ""), padding: "")
    for padding in lexicalXMLWhitespace {
        let padded = try requireLexicalNotationFacts(lexicalNotationDocument(timewise: timewise, staff: staff, padding: padding), padding: padding)
        #expect(padded.notes.map(\.sourceID) == canonical.notes.map(\.sourceID))
        #expect(padded.notes.map(\.writtenPitch) == canonical.notes.map(\.writtenPitch))
        #expect(padded.notes.map(\.durationTicks) == canonical.notes.map(\.durationTicks))
    }
}
