import Foundation
import MusicXML
import Testing
import ZIPFoundation

private let pointDirectionMeasure = """
<attributes><divisions>4</divisions><time><beats>2</beats><beat-type>4</beat-type></time><staves>2</staves></attributes>
<barline location="left"><repeat direction="forward"/></barline>
<note><rest/><duration>4</duration><voice>3</voice><type>quarter</type><staff>2</staff></note>
<direction placement="above" id="d1">
<direction-type><dynamics color="#123456" id="dyn" placement="below"><sfz/><p/></dynamics><dynamics><ff/></dynamics></direction-type>
<direction-type><words font-style="italic" id="w1">dolce</words><words default-x="15">espressivo</words></direction-type>
<offset sound="no">-2</offset><voice>3</voice><staff>2</staff>
</direction>
<direction placement="above"><direction-type><metronome parentheses="yes" print-object="no"><beat-unit>eighth</beat-unit><beat-unit-dot/><per-minute>60-72</per-minute></metronome></direction-type><offset sound="yes">1</offset><voice>3</voice><staff>2</staff><sound tempo="90"/></direction>
<note><rest/><duration>4</duration><voice>3</voice><type>quarter</type><staff>2</staff></note>
<direction><direction-type><words>end</words></direction-type><voice>3</voice><staff>2</staff></direction>
<barline location="right"><repeat direction="backward"/></barline>
"""

@Test(arguments: Array(0..<8))
func writtenDirectionsRetainSourceTreeScopesAndRepeatBoundary(variant: Int) throws {
    let header = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
    let document = variant & 1 == 0
        ? "<score-partwise version=\"4.0\">\(header)<part id=\"P1\"><measure number=\"a\">\(pointDirectionMeasure)</measure></part></score-partwise>"
        : "<score-timewise version=\"4.0\">\(header)<measure number=\"a\"><part id=\"P1\">\(pointDirectionMeasure)</part></measure></score-timewise>"
    let data = try #require(document.data(using: variant & 2 == 0 ? .utf8 : .utf16))
    let score: MusicXMLScore
    if variant & 4 != 0 {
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
        score = try MusicXMLParser(ticksPerQuarter: 3840).parse(fileURL: url)
    } else {
        score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: data)
    }
    let q = 3840
    let events = score.writtenDirections
    let elements = try events.map { try #require($0.sourceElement) }
    try #require(events.count == 6)
    #expect(elements.map(\.name) == ["dynamics", "dynamics", "words", "words", "metronome", "words"])
    #expect(events.map(\.sourceElementOrdinal) == [0, 1, 2, 3, 0, 0])
    #expect(events.map(\.tick) == [q/2, q/2, q/2, q, q+q/4, 2*q])
    #expect(events.allSatisfy { $0.scope == MusicXMLScope(partID: "P1", staff: 2, voice: 3) })
    #expect(events.allSatisfy { $0.sourceID.sourceMeasureNumberToken == "a" && $0.voiceToken == "3" })
    #expect(events.map(\.offsetToken) == ["-2", "-2", "-2", "-2", "1", nil])
    #expect(events.map { $0.sourceOffsetAttributes.sourceValue(for: "sound") } == ["no", "no", "no", "no", "yes", nil])
    #expect(Set(events.map(\.id)).count == events.count)
    #expect(events[0].sourceDirectionAttributes.sourceValue(for: "id") == "d1")
    #expect(elements[0].attributes["id"] == "dyn")
    #expect(elements[0].attributes["placement"] == "below")
    #expect(events[0].placementToken == "above")
    #expect(elements[0].children.map(\.name) == ["sfz", "p"])
    #expect(elements[1].children.map(\.name) == ["ff"])
    #expect(elements[2].text == "dolce")
    #expect(elements[3].text == "espressivo")
    #expect(events[4].isPrintObjectVisible == false)
    #expect(elements[4].children.map(\.name) == ["beat-unit", "beat-unit-dot", "per-minute"])
    #expect(elements[4].children.last?.text == "60-72")
    #expect(score.filtering(toPartIDs: []).writtenDirections.isEmpty)
    #expect(score.filtering(toPartIDs: ["P1"]).writtenDirections == events)

    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: score)
    try #require(expanded.writtenDirections.count == 12)
    #expect(Set(expanded.writtenDirections.map(\.id)).count == 12)
    for pass in 0...1 {
        let actual = expanded.writtenDirections.filter { $0.performedOccurrenceIndex == pass }
        #expect(actual.map(\.sourceID) == events.map(\.sourceID))
        #expect(actual.map(\.sourceElement) == events.map(\.sourceElement))
        #expect(actual.map(\.tick) == events.map { $0.tick + pass * 2*q })
        #expect(actual.allSatisfy { $0.measureStartTick == pass * 2*q })
    }
    #expect(score.tempoEvents.contains { $0.quarterBPM == 90 })
}
