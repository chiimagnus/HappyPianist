import Foundation
import MusicXML
import Testing

@Suite struct MusicXMLTupletPresenceTests {
    @Test func typedEditsMatchConstructionAndClearingRemovesTheCurrentDeclaration() {
        for number in [Int.min, -1, 0, 1, 7, Int.max] {
            var edited = MusicXMLTupletPortion()
            edited.number = number
            #expect(edited == MusicXMLTupletPortion(number: number))
            #expect(edited.hasNumber)
            var cleared = edited
            cleared.number = nil
            #expect(cleared == MusicXMLTupletPortion())
            #expect(edited.number == number && edited.hasNumber)
        }
        for type in MusicXMLNoteType.allCases {
            var edited = MusicXMLTupletPortion()
            edited.noteType = type
            #expect(edited == MusicXMLTupletPortion(noteType: type))
            #expect(edited.hasType)
            var cleared = edited
            cleared.noteType = nil
            #expect(cleared == MusicXMLTupletPortion())
            #expect(edited.noteType == type && edited.hasType)
        }
    }

    @Test func explicitPresenceOverridesRemainLastWrites() {
        let constructed = MusicXMLTupletPortion(number: 7, noteType: .eighth,
            hasNumber: false, hasType: false)
        #expect(constructed.hasNumber && constructed.hasType)
        var explicit = MusicXMLTupletPortion(hasNumber: true, hasType: true)
        #expect(explicit.number == nil && explicit.noteType == nil)
        #expect(explicit.hasNumber && explicit.hasType)
        explicit.number = 7
        explicit.noteType = .eighth
        explicit.hasNumber = false
        explicit.hasType = false
        #expect(explicit.number == 7 && explicit.noteType == .eighth)
        #expect(!explicit.hasNumber && !explicit.hasType)
        explicit.number = 7
        explicit.noteType = .eighth
        #expect(explicit.hasNumber && explicit.hasType)
        explicit.number = nil
        explicit.noteType = nil
        #expect(!explicit.hasNumber && !explicit.hasType)
        explicit.hasNumber = true
        explicit.hasType = true
        #expect(explicit == MusicXMLTupletPortion(hasNumber: true, hasType: true))
    }

    @Test(arguments: ["tuplet-actual", "tuplet-normal"])
    func parsedPresenceDistinguishesOmittedEmptyInvalidAndTypedValues(side: String) throws {
        let numbers: [(String?, Int?)] = [
            (nil, nil), ("", nil), (" ", nil), ("bad", nil), ("-1", nil),
            ("0", 0), ("7", 7), ("+7", 7), ("07", 7), (" 7 ", 7),
            ("\u{00A0}7\u{00A0}", nil), ("9223372036854775808", nil),
        ]
        for (token, expected) in numbers {
            let body = token.map { "<tuplet-number color=\"#123456\">\($0)</tuplet-number>" } ?? ""
            let parsed = try parsePortion(side: side, body: body)
            #expect(parsed.number == expected)
            #expect(parsed.hasNumber == (token != nil))
            #expect(parsed.numberToken == token)
            #expect(parsed.noteType == nil && !parsed.hasType)
            #expect(parsed.numberStyle.color == (token == nil ? nil : 0xFF123456))
        }
        // note-type-value is xs:string; numeric tuplet-number uses XML whitespace collapse.
        let types: [(String?, MusicXMLNoteType?)] =
            [(nil, nil), ("", nil), (" ", nil), ("future", nil), ("EIGHTH", nil), (" eighth ", nil), ("\u{00A0}eighth\u{00A0}", nil)]
            + MusicXMLNoteType.allCases.map { (Optional($0.rawValue), Optional($0)) }
        for (token, expected) in types {
            let body = token.map { "<tuplet-type color=\"#654321\">\($0)</tuplet-type>" } ?? ""
            let parsed = try parsePortion(side: side, body: body)
            #expect(parsed.noteType == expected)
            #expect(parsed.hasType == (token != nil))
            #expect(parsed.typeToken == token)
            #expect(parsed.number == nil && !parsed.hasNumber)
            #expect(parsed.typeStyle.color == (token == nil ? nil : 0xFF654321))
        }
    }

    @Test func editingParsedPortionsKeepsSourceTokensAndOtherFacts() throws {
        for (number, type) in [("05", "eighth"), ("bad", "future"), ("", "")] {
            let source = try parsePortion(side: "tuplet-actual", body:
                "<tuplet-number color=\"#123456\">\(number)</tuplet-number>"
                + "<tuplet-type color=\"#654321\">\(type)</tuplet-type><tuplet-dot color=\"#ABCDEF\"/>")
            var omitted = source
            omitted.number = nil
            omitted.noteType = nil
            #expect(!omitted.hasNumber && !omitted.hasType)
            #expect(omitted.numberToken == number && omitted.typeToken == type)
            var edited = source
            edited.number = 7
            edited.noteType = .quarter
            #expect(edited.number == 7 && edited.noteType == .quarter)
            #expect(edited.hasNumber && edited.hasType)
            #expect(edited.numberToken == number && edited.typeToken == type)
            #expect(edited.numberStyle == source.numberStyle && edited.typeStyle == source.typeStyle)
            #expect(edited.dotStyles == source.dotStyles && edited.dotCount == 1)
            edited.number = nil
            edited.noteType = nil
            #expect(!edited.hasNumber && !edited.hasType)
            #expect(edited.numberToken == number && edited.typeToken == type)
            #expect(source.hasNumber && source.hasType)
            let cleared = MusicXMLTuplet(role: .start, actual: edited)
            #expect(cleared.unsupportedDisplayTokens.isEmpty)
            edited.hasNumber = true
            edited.hasType = true
            let unsupported = MusicXMLTuplet(role: .start, actual: edited)
            #expect(unsupported.unsupportedDisplayTokens == [type, number])
        }
    }

    private func parsePortion(side: String, body: String) throws -> MusicXMLTupletPortion {
        // A dot keeps the portion available when both graphical units are omitted.
        let contents = body.isEmpty ? "<tuplet-dot/>" : body
        let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions></attributes>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type>
        <notations><tuplet type="start"><\(side)>\(contents)</\(side)></tuplet></notations></note>
        </measure></part></score-partwise>
        """
        let score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: Data(xml.utf8))
        let tuplet = try #require(score.notes.first?.tuplets.first)
        return try #require(side == "tuplet-actual" ? tuplet.actual : tuplet.normal)
    }
}
