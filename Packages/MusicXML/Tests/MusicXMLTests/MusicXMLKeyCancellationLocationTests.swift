import Foundation
import MusicXML
import Testing

struct MusicXMLKeyCancellationLocationTests {
    @Test(arguments: [false, true])
    func parsedKeyCancellationUsesWrittenLocationsAndKeepsUnknownTokens(timewise: Bool) throws {
        let cases: [(String?, String?, MusicXMLKeyCancellation.Location?)] = [
            ("left", "left", .before), ("right", "right", .after),
            ("before-barline", "before-barline", .beforeBarline),
            (nil, nil, nil), ("", nil, nil), ("unknown", "unknown", nil),
            ("before", "before", nil), ("after", "after", nil),
            ("RIGHT", "RIGHT", nil), (" right ", "right", .after)
        ]
        for (token, sourceToken, expected) in cases {
            let location = token.map { " location=\"\($0)\"" } ?? ""
            let content = """
            <attributes><divisions>1</divisions><key><cancel\(location)>2</cancel><fifths>-1</fifths></key></attributes>
            <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
            """
            let body = timewise
                ? "<measure number=\"1\"><part id=\"P1\">\(content)</part></measure>"
                : "<part id=\"P1\"><measure number=\"1\">\(content)</measure></part>"
            let root = timewise ? "score-timewise" : "score-partwise"
            let xml = """
            <\(root) version="4.0">
            <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
            \(body)
            </\(root)>
            """
            let score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: Data(xml.utf8))
            #expect(score.keySignatureEvents.count == 1)
            let event = try #require(score.keySignatureEvents.first)
            let cancellation = try #require(event.cancellation)
            #expect(cancellation.fifths == 2 && event.fifths == -1)
            #expect(cancellation.location == expected, Comment(rawValue: token ?? "omitted"))
            #expect(cancellation.locationToken == sourceToken)
            #expect(score.keySignature(atTick: 0, partID: "P1")?.cancellation == cancellation)
            #expect(score.filtering(toPartIDs: ["P1"]).keySignatureEvents.first?.cancellation == cancellation)
        }
        #expect(MusicXMLKeyCancellation.Location.before.rawValue == "left")
        #expect(MusicXMLKeyCancellation.Location.after.rawValue == "right")
        #expect(MusicXMLKeyCancellation.Location.beforeBarline.rawValue == "before-barline")
    }
}
