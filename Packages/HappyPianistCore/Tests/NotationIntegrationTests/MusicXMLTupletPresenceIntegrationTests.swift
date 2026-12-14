import Foundation
import MusicCore
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Suite struct MusicXMLTupletPresenceIntegrationTests {
    @Test func editedSDKUnitsReachActualDisplayInsteadOfRhythmDefaults() throws {
        var portion = MusicXMLTupletPortion(dotCount: 1)
        portion.number = 7
        portion.noteType = .eighth
        let native = MusicXMLTuplet(role: .start, showNumber: .both, showType: .both,
            actual: portion, normal: portion)
        let mapped = MusicXMLCoreMapping.tuplet(native)
        let display = GrandStaffTupletDisplay(tuplet: mapped, rhythm: rhythm)
        #expect(display.actual.number == 7 && display.normal.number == 7)
        #expect(display.actual.noteType == .eighth && display.normal.noteType == .eighth)
        #expect(display.actual.dotCount == 1 && display.normal.dotCount == 1)
        let label = try #require(display.label)
        #expect(!label.runs.isEmpty && !label.bounds.isNull)
        #expect(mapped.actual == ScoreTupletPortion(number: 7, noteType: .eighth, dotCount: 1))
        let expected = GrandStaffTupletDisplay(tuplet: .init(sourceID: nil, groupID: "1", role: .start,
            showNumber: .both, showType: .both,
            actual: .init(number: 7, noteType: .eighth, dotCount: 1),
            normal: .init(number: 7, noteType: .eighth, dotCount: 1)), rhythm: rhythm)
        let inherited = GrandStaffTupletDisplay(tuplet: .init(sourceID: nil, groupID: "1", role: .start,
            showNumber: .both, showType: .both), rhythm: rhythm)
        #expect(display.label == expected.label)
        #expect(display.label != inherited.label)
    }

    @Test func clearingParsedTypedUnitsRestoresDefaultsWithoutReinterpretingSourceTokens() throws {
        let original = try parsedTuplet(body:
            "<tuplet-actual><tuplet-number>05</tuplet-number><tuplet-type>eighth</tuplet-type></tuplet-actual>")
        var portion = try #require(original.actual)
        portion.number = nil
        portion.noteType = nil
        #expect(portion.numberToken == "05" && portion.typeToken == "eighth")
        #expect(original.actual?.hasNumber == true && original.actual?.hasType == true)
        let source = MusicXMLTuplet(role: .start, showNumber: .both, showType: .both,
            actual: portion, normal: portion)
        let display = GrandStaffTupletDisplay(tuplet: MusicXMLCoreMapping.tuplet(source), rhythm: rhythm)
        #expect(display.actual.number == 3 && display.normal.number == 2)
        #expect(display.actual.noteType == .quarter && display.normal.noteType == .half)
        #expect(display.actual.dotCount == 1 && display.normal.dotCount == 2)
        #expect(display.label != nil)
        let inherited = GrandStaffTupletDisplay(tuplet: .init(sourceID: nil, groupID: "1", role: .start,
            showNumber: .both, showType: .both), rhythm: rhythm)
        #expect(display.label == inherited.label)
    }

    @Test func explicitInvalidUnitsSuppressFallbackWhileNeutralFalseStillSelectsDefaults() throws {
        for (number, type) in [("", ""), ("bad", "future"), ("-1", "EIGHTH")] {
            let parsed = try parsedTuplet(body:
                "<tuplet-actual><tuplet-number>\(number)</tuplet-number><tuplet-type>\(type)</tuplet-type></tuplet-actual>")
            let invalid = GrandStaffTupletDisplay(tuplet: MusicXMLCoreMapping.tuplet(parsed), rhythm: rhythm)
            #expect(invalid.actual.number == nil && invalid.actual.noteType == nil)
            #expect(invalid.actual.dotCount == 0 && invalid.label == nil)
        }
        var neutral = ScoreTupletPortion(number: 7, hasNumber: false,
            noteType: .eighth, hasType: false)
        let defaultDisplay = display(neutral)
        #expect(defaultDisplay.actual.number == 3 && defaultDisplay.actual.noteType == .quarter)
        neutral.number = 7
        neutral.noteType = .eighth
        let editedDisplay = display(neutral)
        #expect(editedDisplay.actual.number == 7 && editedDisplay.actual.noteType == .eighth)
        neutral.hasNumber = false
        neutral.hasType = false
        #expect(display(neutral).actual == defaultDisplay.actual)
        neutral.number = nil
        neutral.noteType = nil
        neutral.hasNumber = true
        neutral.hasType = true
        let unsupported = display(neutral)
        #expect(unsupported.actual.isEmpty && unsupported.label == nil)
    }

    @Test func showNumberSchemaTokensKeepExplicitPresenceThroughActualDisplay() throws {
        let cases: [(String?, ScoreTupletDisplayMode)] = [
            (nil, .actual), ("", .none), (" ", .none), (" actual ", .actual),
            ("both", .both), ("none", .none), ("\t\r\nboth\t\r\n", .both), (" none ", .none),
            ("ACTUAL", .none), ("\u{00A0}actual\u{00A0}", .none), ("\u{3000}both\u{3000}", .none),
            ("unknown", .none), ("curved", .none), ("straight", .none),
        ]
        for (token, mode) in cases {
            let attributes = token.map {
                let raw = $0.replacingOccurrences(of: "\t", with: "&#x9;")
                    .replacingOccurrences(of: "\r", with: "&#xD;").replacingOccurrences(of: "\n", with: "&#xA;")
                return "show-number=\"\(raw)\""
            } ?? ""
            let native = try parsedTuplet(attributes: attributes, showType: "none")
            let mapped = MusicXMLCoreMapping.tuplet(native)
            #expect(mapped.showNumber == mode)
            let result = GrandStaffTupletDisplay(tuplet: mapped, rhythm: rhythm)
            #expect(result.actual.number == (mode == .none ? nil : 3))
            #expect(result.normal.number == (mode == .both ? 2 : nil))
            #expect(result.actual.noteType == nil && result.normal.noteType == nil)
            #expect((result.label == nil) == (mode == .none))
            // show-tuplet is xs:token; invalid declarations do not become an omitted default.
            #expect(native.showNumberToken == token)
        }
        let explicit = MusicXMLTuplet(role: .start, showNumber: .both, showType: MusicXMLTupletDisplayMode.none)
        let displayed = GrandStaffTupletDisplay(tuplet: MusicXMLCoreMapping.tuplet(explicit), rhythm: rhythm)
        #expect(displayed.actual.number == 3 && displayed.normal.number == 2 && displayed.label != nil)
    }

    private var rhythm: ScoreWrittenRhythm {
        .init(noteType: .quarter, dotCount: 1,
            timeModification: .init(actualNotes: 3, normalNotes: 2, normalType: .half, normalDotCount: 2))
    }

    private func display(_ portion: ScoreTupletPortion) -> GrandStaffTupletDisplay {
        GrandStaffTupletDisplay(tuplet: .init(sourceID: nil, groupID: "1", role: .start,
            showNumber: .actual, showType: .actual, actual: portion), rhythm: rhythm)
    }

    private func parsedTuplet(attributes: String = "", showType: String = "actual",
                              body: String = "") throws -> MusicXMLTuplet {
        let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions></attributes>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type>
        <notations><tuplet type="start" show-type="\(showType)" \(attributes)>\(body)</tuplet></notations></note>
        </measure></part></score-partwise>
        """
        let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        #expect(score.source?.originalData == Data(xml.utf8) && score.notes.first?.sourceID?.partID == "P1")
        return try #require(score.notes.first?.tuplets.first)
    }
}
