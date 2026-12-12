import Foundation
import MusicXML
import Testing

@Suite struct MusicXMLCurrentNumberTests {
    @Test func publicCurrentNumbersDoNotReadRetainedLexicalProvenance() {
        let cases: [(Int?, String?, String, Bool)] = [
            (2, "1", "2", true), (1, "01", "1", true), (16, " 01 ", "16", true),
            (0, "1", "0", false), (17, "1", "17", false), (-1, "2", "-1", false),
            (nil, "2", "1", false), (nil, "", "1", false), (nil, "group-A", "1", false),
            (nil, nil, "1", true), (2, nil, "2", true), (2, "group-A", "2", true)
        ]
        for (value, raw, expected, valid) in cases {
            let number = MusicXMLNumberLevel(value: value, rawValue: raw)
            let tie = MusicXMLTie(sourceElement: .notation, role: .start, numberLevel: number)
            let slur = MusicXMLSlur(role: .start, numberLevel: number)
            let tuplet = MusicXMLTuplet(role: .start, numberLevel: number)
            #expect(tie.numberLevel == number && slur.numberLevel == number && tuplet.numberLevel == number)
            #expect(number.isValid == valid)
            #expect(tie.matchingNumber == expected)
            #expect(slur.matchingNumber == expected)
            #expect(tuplet.matchingNumber == expected)
        }
    }

    @Test func parsedNumbersKeepTheEstablishedMatchingLabels() throws {
        let cases: [(String?, String, String?)] = [
            (nil, "1", nil), ("", "1", nil), (" ", "1", nil), ("01", "01", "01"), ("1", "1", "1"),
            (" 16 ", "16", "16"), ("0", "0", "0"), ("17", "17", "17"), ("group-A", "group-A", "group-A")
        ]
        for (raw, expected, tupletSourceToken) in cases {
            let score = try source(start: raw, stop: raw)
            let note = try #require(score.notes.first)
            #expect(note.ties.first?.matchingNumber == expected)
            #expect(note.slurs.first?.matchingNumber == expected)
            #expect(note.tuplets.first?.matchingNumber == expected)
            #expect(note.ties.first?.numberLevel.rawValue == raw)
            #expect(note.slurs.first?.numberLevel.rawValue == raw)
            // The existing tuplet parser passes its trimmed nonempty token into the typed declaration.
            #expect(note.tuplets.first?.numberLevel.rawValue == tupletSourceToken)
        }
    }

    @Test func publicExplicitMatchingLabelsRemainIndependentOfProvenance() {
        let labels: [(String, String)] = [("01", "01"), (" group-A ", "group-A"), ("", "1"), (" ", "1"), ("Group-A", "Group-A"), ("2", "2")]
        for value: Int? in [nil, 2] {
            for (label, expected) in labels {
                let number = MusicXMLNumberLevel(value: value, rawValue: "1")
                let tie = MusicXMLTie(sourceElement: .notation, role: .start, numberLevel: number, matchingNumber: label)
                let slur = MusicXMLSlur(role: .start, numberLevel: number, matchingNumber: label)
                let tuplet = MusicXMLTuplet(role: .start, numberLevel: number, matchingNumber: label)
                #expect(tie.matchingNumber == expected && slur.matchingNumber == expected && tuplet.matchingNumber == expected)
                #expect(tie.numberLevel == number && slur.numberLevel == number && tuplet.numberLevel == number)
                #expect(tie.numberToken == label && slur.numberToken == label && tuplet.numberToken == label)
            }
        }
    }

    private func source(start: String?, stop: String?, includeTies: Bool = true) throws -> MusicXMLScore {
        func declarations(_ role: String, _ number: String?) -> String {
            let attribute = number.map { " number=\"\($0)\"" } ?? ""
            let tied = includeTies ? "<tied type=\"\(role)\"\(attribute)/>" : ""
            return tied + "<slur type=\"\(role)\"\(attribute)/><tuplet type=\"\(role)\"\(attribute)/>"
        }
        return try MusicXMLParser(ticksPerQuarter: 3840).parse(data: Data("""
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions></attributes>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff><notations>\(declarations("start", start))</notations></note>
        <forward><duration>1</duration></forward>
        <note><pitch><step>D</step><octave>4</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff><notations>\(declarations("stop", stop))</notations></note>
        </measure></part></score-partwise>
        """.utf8))
    }

}
