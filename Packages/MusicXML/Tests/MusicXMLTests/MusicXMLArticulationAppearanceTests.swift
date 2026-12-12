import Foundation
import MusicXML
import Testing
import ZIPFoundation

@Test(arguments: Array(0..<8))
func articulationSourceIdentityVisibilityAndShapeSurviveImportAndRepeat(variant: Int) throws {
    let timewise = variant & 1 != 0
    let utf16 = variant & 2 != 0
    let compressed = variant & 4 != 0
    let header = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
    let body = """
    <attributes><divisions>2</divisions><time><beats>2</beats><beat-type>4</beat-type></time><staves>2</staves></attributes>
    <barline location="left"><repeat direction="forward"/></barline>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>2</duration><voice>2</voice><type>quarter</type><staff>2</staff>
      <notations><articulations><accent placement="above" default-x="4" color="#123456"/><accent placement="below"/><strong-accent type="down"/><detached-legato/><soft-accent/><breath-mark>tick</breath-mark><caesura>single</caesura><other-articulation>future</other-articulation></articulations><ornaments><trill-mark/></ornaments></notations>
      <notations print-object="no"><articulations><accent/><breath-mark>salzedo</breath-mark></articulations></notations>
    </note>
    <note print-object="no"><pitch><step>D</step><octave>4</octave></pitch><duration>2</duration><voice>2</voice><type>quarter</type><staff>2</staff><notations><articulations><staccato/><caesura>curved</caesura></articulations></notations></note>
    <barline location="right"><repeat direction="backward"/></barline>
    """
    let xml = timewise
        ? "<score-timewise version=\"4.0\">\(header)<measure number=\"1\"><part id=\"P1\">\(body)</part></measure></score-timewise>"
        : "<score-partwise version=\"4.0\">\(header)<part id=\"P1\"><measure number=\"1\">\(body)</measure></part></score-partwise>"
    let data = try #require(xml.data(using: utf16 ? .utf16 : .utf8))
    let score: MusicXMLScore
    if compressed {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory.appending(path: "META-INF"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try Data("<container><rootfiles><rootfile full-path=\"score.xml\"/></rootfiles></container>".utf8)
            .write(to: directory.appending(path: "META-INF/container.xml"))
        try data.write(to: directory.appending(path: "score.xml"))
        let url = directory.appending(path: "score.mxl")
        let archive = try Archive(url: url, accessMode: .create)
        try archive.addEntry(with: "META-INF/container.xml", relativeTo: directory, compressionMethod: .deflate)
        try archive.addEntry(with: "score.xml", relativeTo: directory, compressionMethod: .deflate)
        score = try MusicXMLParser(ticksPerQuarter: 3840).parse(fileURL: url)
    } else {
        score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: data)
    }
    try #require(score.notes.count == 2)
    let note = score.notes[0]
    let signs = note.appearance.articulationAppearances
    try #require(signs.count == 7)
    #expect(signs.map(\.rawElementToken) == ["accent", "accent", "strong-accent", "detached-legato", "soft-accent", "other-articulation", "accent"])
    #expect(signs.compactMap(\.writtenArticulation) == [.accent, .accent, .strongAccentDown, .detachedLegato, .softAccent, .accent])
    #expect(signs[0].style.sourceAttributes == .init(["placement": "above", "default-x": "4", "color": "#123456"]))
    #expect(signs[1].style.placement == .below)
    #expect(signs[5].textToken == "future")
    #expect(signs[5].writtenArticulation == nil)
    #expect(signs.dropLast().allSatisfy { $0.isPrintObjectVisible })
    #expect(!signs[6].isPrintObjectVisible)
    #expect(note.articulations == [.accent, .detachedLegato])
    let pauses = note.performanceNotations.compactMap(\.pauseAppearance)
    #expect(pauses.compactMap(\.writtenArticulation) == [.breathTick, .caesuraSingle, .breathSalzedo])
    #expect(pauses.map(\.isPrintObjectVisible) == [true, true, false])
    let ids = signs.compactMap(\.sourceID) + note.performanceNotations.compactMap(\.sourceID)
    #expect(ids.count == signs.count + note.performanceNotations.count)
    #expect(Set(ids).count == ids.count)
    #expect(ids.allSatisfy { $0.sourceNoteID == note.sourceID })
    #expect(score.notes[1].appearance.articulationAppearances.first?.isPrintObjectVisible == false)
    #expect(score.notes[1].performanceNotations.first?.pauseAppearance?.isPrintObjectVisible == false)
    let filtered = score.filtering(toPartIDs: ["P1"])
    #expect(filtered.notes.map(\.appearance) == score.notes.map(\.appearance))
    #expect(filtered.notes.map(\.performanceNotations) == score.notes.map(\.performanceNotations))
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: filtered)
    #expect(expanded.notes.map(\.appearance) == score.notes.map(\.appearance) + score.notes.map(\.appearance))
    #expect(expanded.notes.map(\.performanceNotations) == score.notes.map(\.performanceNotations) + score.notes.map(\.performanceNotations))
}
