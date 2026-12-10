import Foundation
import MusicCore
import MusicXML
import Testing
import ZIPFoundation

private let wedgeSourceBody = """
<attributes><divisions>2</divisions><time><beats>2</beats><beat-type>4</beat-type></time><staves>2</staves></attributes>
<barline location="left"><repeat direction="forward"/></barline>
<note><pitch><step>C</step><octave>4</octave></pitch><duration>2</duration><voice>3</voice><type>quarter</type><staff>2</staff></note>
<direction placement="above"><direction-type><wedge type="crescendo" number="1" spread="0" niente="yes" line-type="dashed" dash-length="4" space-length="2" default-x="15" default-y="18" relative-x="3" relative-y="-2" color="#112233" id="w1"/></direction-type><direction-type><wedge type="diminuendo" number="2" spread="16"/></direction-type><offset sound="no">-1</offset><voice>3</voice><staff>2</staff></direction>
<direction placement="above"><direction-type><wedge type="continue" number="1" spread="8"/></direction-type><offset sound="yes">0.5</offset><voice>3</voice><staff>2</staff></direction>
<note><pitch><step>D</step><octave>4</octave></pitch><duration>2</duration><voice>3</voice><type>quarter</type><staff>2</staff></note>
<direction placement="above"><direction-type><wedge type="stop" number="1" spread="14"/></direction-type><direction-type><wedge type="stop" number="2" niente="yes"/></direction-type><voice>3</voice><staff>2</staff></direction>
<barline location="right"><repeat direction="backward"/></barline>
"""

private func wedgeSourceXML(timewise: Bool) -> String {
    let header = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
    if timewise {
        return "<score-timewise version=\"4.0\">\(header)<measure number=\"a\"><part id=\"P1\">\(wedgeSourceBody)</part></measure></score-timewise>"
    }
    return "<score-partwise version=\"4.0\">\(header)<part id=\"P1\"><measure number=\"a\">\(wedgeSourceBody)</measure></part></score-partwise>"
}

@Test(arguments: Array(0..<8))
func wedgeSourceRetainsAllEndpointsStylesScopesAndSeparateClocks(variant: Int) throws {
    let timewise = variant & 1 != 0
    let utf16 = variant & 2 != 0
    let compressed = variant & 4 != 0
    let document = wedgeSourceXML(timewise: timewise)
    let data = try #require(document.data(using: utf16 ? .utf16 : .utf8))
    let score: MusicXMLScore
    if compressed {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder.appending(path: "META-INF"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data("<container><rootfiles><rootfile full-path=\"score.xml\"/></rootfiles></container>".utf8)
            .write(to: folder.appending(path: "META-INF/container.xml"))
        try data.write(to: folder.appending(path: "score.xml"))
        let url = folder.appending(path: "source.mxl")
        let archive = try Archive(url: url, accessMode: .create)
        try archive.addEntry(with: "META-INF/container.xml", relativeTo: folder, compressionMethod: .deflate)
        try archive.addEntry(with: "score.xml", relativeTo: folder, compressionMethod: .deflate)
        score = try MusicXMLParser().parse(fileURL: url)
    } else {
        score = try MusicXMLParser().parse(data: data)
    }
    let q = ScoreTimebase.ticksPerQuarter
    let events = score.wedgeEvents
    try #require(events.count == 5)
    #expect(events.map(\.kind) == [.crescendoStart, .diminuendoStart, .continue, .stop, .stop])
    #expect(events.map(\.tick) == [q, q, q + q / 4, 2*q, 2*q])
    #expect(events.map(\.writtenTick) == [q / 2, q / 2, q + q / 4, 2*q, 2*q])
    #expect(events.allSatisfy { $0.scope == ScoreEventScope(partID: "P1", staff: 2, voice: 3) })
    #expect(events.allSatisfy { $0.voiceToken == "3" && $0.sourceID?.sourceMeasureNumberToken == "a" })
    #expect(events.map(\.sourceElementOrdinal) == [0, 1, 0, 0, 1])
    #expect(Set(events.compactMap(\.endpointID)).count == 5)
    #expect(events[0].appearance == ScoreWedgeAppearance(
        placementToken: "above", spreadToken: "0", nienteToken: "yes",
        lineTypeToken: "dashed", dashLengthToken: "4", spaceLengthToken: "2",
        defaultXToken: "15", defaultYToken: "18", relativeXToken: "3",
        relativeYToken: "-2", colorToken: "#112233", sourceElementID: "w1"
    ))
    #expect(events[2].appearance.spreadToken == "8")
    #expect(events[4].appearance.nienteToken == "yes")
    let filtered = score.filtering(toPartIDs: ["P1"])
    #expect(filtered.wedgeEvents == events)
    #expect(score.filtering(toPartIDs: []).wedgeEvents.isEmpty)

    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: filtered)
    try #require(expanded.wedgeEvents.count == 10)
    #expect(Set(expanded.wedgeEvents.compactMap(\.endpointID)).count == 10)
    for pass in 0...1 {
        let occurrence = expanded.wedgeEvents.filter { $0.performedOccurrenceIndex == pass }
        try #require(occurrence.count == 5)
        #expect(occurrence.map(\.writtenTick) == events.map { $0.writtenTick + pass * 2*q })
        #expect(occurrence.map(\.tick) == events.map { $0.tick + pass * 2*q })
        #expect(occurrence.map(\.appearance) == events.map(\.appearance))
        #expect(occurrence.map(\.sourceID) == events.map(\.sourceID))
    }
}

@Test
func wedgeSourceRetainsUnsupportedTypeAndLexicalVoiceWithoutInventingMeaning() throws {
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>1</divisions></attributes>
    <direction><direction-type><wedge type="future" number="17"/></direction-type><voice>upper</voice><staff>1</staff></direction>
    <direction><direction-type><wedge type="crescendo" number="01"/></direction-type><voice>upper</voice><staff>1</staff></direction>
    <note><rest/><duration>1</duration><type>quarter</type></note>
    </measure></part></score-partwise>
    """
    let events = try MusicXMLParser().parse(data: Data(xml.utf8)).wedgeEvents
    try #require(events.count == 2)
    #expect(events[0].kind == .unsupported("future"))
    #expect(events[0].numberToken == "17")
    #expect(events[1].numberToken == "01")
    #expect(events[1].normalizedNumberToken == "1")
    #expect(events.allSatisfy { $0.voiceToken == "upper" && $0.scope.voice == nil })
    #expect(events[1].pairKey.voice == "upper")
}

@Test
func directionOffsetDoesNotTrapOnUnrepresentableTicks() {
    let resolver = MusicXMLDirectionOffsetResolver()
    #expect(resolver.offsetTicks(rawDivisions: Double.greatestFiniteMagnitude, divisions: 1) == nil)
    #expect(resolver.offsetTicks(rawDivisions: -Double.greatestFiniteMagnitude, divisions: 1) == nil)
    #expect(resolver.offsetTicks(rawDivisions: Double(Int.max), divisions: 1) == nil)
    #expect(resolver.absoluteTick(directionStartTick: Int.max, offsetTicks: 1) == Int.max)
    #expect(resolver.absoluteTick(directionStartTick: 0, offsetTicks: Int.min) == 0)
}
