import Foundation
import MusicXML
import Testing

@Suite
struct MusicXMLUnpitchedTests {
    struct Fixture: Sendable {
        let name: String
        let content: String
        let position: MusicXMLUnpitched.Position?
        static let all: [Self] = [
            .init(name: "empty", content: "", position: .staffMiddle),
            .init(name: "root-space", content: " \t&#xD;\n", position: .staffMiddle),
            .init(name: "display", content: "<display-step>D</display-step><display-octave>5</display-octave>",
                position: .display(step: .d, octave: 5)),
            .init(name: "integer-space", content: "<display-step>D</display-step><display-octave> \t+005&#xD;\n </display-octave>",
                position: .display(step: .d, octave: 5)),
            .init(name: "step-padding", content: "<display-step> D </display-step><display-octave>5</display-octave>", position: nil),
            .init(name: "step-case", content: "<display-step>d</display-step><display-octave>5</display-octave>", position: nil),
            .init(name: "step-nbsp", content: "<display-step>\u{a0}D</display-step><display-octave>5</display-octave>", position: nil),
            .init(name: "octave-nbsp", content: "<display-step>D</display-step><display-octave>\u{a0}5</display-octave>", position: nil),
            .init(name: "octave-range", content: "<display-step>D</display-step><display-octave>10</display-octave>", position: nil),
            .init(name: "octave-exp", content: "<display-step>D</display-step><display-octave>5e0</display-octave>", position: nil),
            .init(name: "octave-decimal", content: "<display-step>D</display-step><display-octave>5.0</display-octave>", position: nil),
            .init(name: "step-only", content: "<display-step>D</display-step>", position: nil),
            .init(name: "octave-only", content: "<display-octave>5</display-octave>", position: nil),
            .init(name: "reversed", content: "<display-octave>5</display-octave><display-step>D</display-step>", position: nil),
            .init(name: "unknown-child", content: "<unknown/>", position: nil),
            .init(name: "root-text", content: "x", position: nil)
        ]
    }

    private func score(_ body: String, timewise: Bool) -> String {
        let content = "<attributes><divisions>1</divisions></attributes>" + body
        let measures = timewise
            ? "<measure number=\"1\"><part id=\"P1\">\(content)</part></measure>"
            : "<part id=\"P1\"><measure number=\"1\">\(content)</measure></part>"
        let root = timewise ? "score-timewise" : "score-partwise"
        return "<\(root) version=\"4.0\"><part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>\(measures)</\(root)>"
    }

    @Test(arguments: Fixture.all, [false, true])
    func unpitchedSDKRetainsStrictDisplayAndSource(fixture: Fixture, timewise: Bool) throws {
        let note = "<note><unpitched>\(fixture.content)</unpitched><duration>1</duration><voice>2</voice><type>quarter</type><staff>1</staff></note>"
        let bytes = Data(score(note, timewise: timewise).utf8)
        let parsed = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: bytes)
        let event = try #require(parsed.notes.first)
        let value = try #require(event.unpitched)
        #expect(value.position == fixture.position)
        #expect(event.writtenPitch == nil)
        #expect(!event.isRest)
        #expect(event.voice == 2)
        #expect(event.staff == 1)
        #expect(parsed.source?.originalData == bytes)
        #expect(value.element.name == "unpitched")
        let source = try #require(value.sourceReference)
        let noteSource = try #require(event.sourceReference)
        let originalNotePath = try #require(noteSource.originalElementPath)
        #expect(source.originalElementPath == originalNotePath + [0])
        #expect(source.partwiseElementPath == noteSource.partwiseElementPath + [0])
        if fixture.name == "integer-space" {
            #expect(value.element.children.last?.text == " \t+005\r\n ")
        }
        if fixture.name == "step-padding" {
            #expect(value.element.children.first?.text == " D ")
        }
        if fixture.name == "step-nbsp" {
            #expect(value.element.children.first?.text == "\u{a0}D")
        }
    }

    @Test(arguments: [false, true])
    func unpitchedSDKRepeatKeepsCueGraceChordAndRestDistinct(timewise: Bool) throws {
        let body = """
        <note><unpitched/><duration>1</duration><type>quarter</type></note>
        <note><chord/><unpitched><display-step>D</display-step><display-octave>5</display-octave></unpitched><duration>1</duration><type>quarter</type></note>
        <note><rest><display-step>D</display-step><display-octave>5</display-octave></rest><duration>1</duration><type>quarter</type></note>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
        <note><grace/><unpitched/><type>eighth</type></note>
        <note><cue/><unpitched/><duration>1</duration><type>quarter</type></note>
        <barline location="right"><repeat direction="backward"/></barline>
        """
        let parsed = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: Data(score(body, timewise: timewise).utf8))
        #expect(parsed.notes.count == 6)
        #expect(parsed.notes.map { $0.unpitched?.position } ==
            [.staffMiddle, .display(step: .d, octave: 5), nil, nil, .staffMiddle, .staffMiddle])
        #expect(parsed.notes[1].isChord)
        #expect(parsed.notes[2].isRest)
        #expect(parsed.notes[2].appearance.restDisplayPosition?.step == "D")
        #expect(parsed.notes[3].writtenPitch?.step == "C")
        #expect(parsed.notes[4].isGrace)
        #expect(parsed.notes[4].durationTicks == 0)
        #expect(parsed.notes[5].isCue)
        let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: parsed)
        #expect(expanded.notes.count == 12)
        for (index, note) in expanded.notes.enumerated() {
            let original = parsed.notes[index % 6]
            #expect(note.unpitched == original.unpitched)
            #expect(note.sourceID == original.sourceID)
            #expect(note.sourceReference == original.sourceReference)
            #expect(note.writtenPitch == original.writtenPitch)
            #expect(note.performedOccurrenceIndex == index / 6)
        }
    }
}
