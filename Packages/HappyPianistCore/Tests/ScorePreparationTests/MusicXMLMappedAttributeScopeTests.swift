import Foundation
import MusicCore
import MusicXML
@testable import ScorePreparation
import Testing

@Test(arguments: Array(0...7), [false, true])
func mappedAttributeTimelinePreservesPianoDefaultAndExplicitScopes(mask: Int, splitParts: Bool) throws {
    let time = "<time><beats>3</beats><beat-type>4</beat-type></time>"
    let key = "<key><fifths>2</fifths></key>"
    let clef = "<clef><sign>G</sign><line>2</line></clef>"
    let partIDs = ["P1", "P2", "P3"]
    let parts = partIDs.map { id in
        let attributes = (mask & 1 != 0 && id == "P1" ? time : "")
            + (mask & 2 != 0 && id == (splitParts ? "P2" : "P1") ? key : "")
            + (mask & 4 != 0 && id == (splitParts ? "P3" : "P1") ? clef : "")
        return """
        <part id="\(id)"><measure number="1"><attributes><divisions>1</divisions>\(attributes)</attributes>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff></note>
        </measure></part>
        """
    }.joined()
    let names = partIDs.map { "<score-part id=\"\($0)\"><part-name>\($0)</part-name></score-part>" }.joined()
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data:
        Data("<score-partwise><part-list>\(names)</part-list>\(parts)</score-partwise>".utf8))
    #expect(source.partMetadata.map(\.partID) == partIDs)
    #expect(source.notes.map(\.partID) == partIDs)

    let expectedPart: String?
    switch (mask, splitParts) {
    case (0, _): expectedPart = nil
    case (_, false): expectedPart = "P1"
    case (1, true): expectedPart = "P1"
    case (2, true): expectedPart = "P2"
    case (4, true): expectedPart = "P3"
    default: expectedPart = nil
    }
    let expected: [Int: ScoreEventScope] = expectedPart.map {
        [1: .init(partID: $0, staff: 1, voice: nil), 2: .init(partID: $0, staff: 2, voice: nil)]
    } ?? [:]
    #expect(try MusicXMLCoreMapping.attributeTimeline(source).displayStaffScopes == expected)
    #expect(try MusicXMLCoreMapping.attributeTimeline(source, displayStaffScopes: [:]).displayStaffScopes.isEmpty)
    let explicit: [Int: ScoreEventScope] = [7: .init(partID: "P2", staff: 3, voice: 9)]
    #expect(try MusicXMLCoreMapping.attributeTimeline(source, displayStaffScopes: explicit).displayStaffScopes == explicit)
}
