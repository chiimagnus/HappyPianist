import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import ScorePreparation
import Testing

@Suite struct MusicXMLCurrentNumberMappingTests {
    @Test func changedTypedSlurNumberDrivesActualLegatoWithTheSameSource() throws {
        let original = try source(start: "1", stop: "2", includeTies: false)
        let first = try #require(original.notes.first)
        let declaration = try #require(first.slurs.first)
        let edited = MusicXMLSlur(sourceID: declaration.sourceID, role: .start,
            numberLevel: .init(value: 2, rawValue: declaration.numberLevel.rawValue),
            appearance: declaration.appearance, isPrintObjectVisible: declaration.isPrintObjectVisible)
        let fresh = MusicXMLSlur(sourceID: declaration.sourceID, role: .start,
            numberLevel: .init(value: 2), appearance: declaration.appearance,
            isPrintObjectVisible: declaration.isPrintObjectVisible)
        var current = original
        current.notes[0] = replacingSlurs(first, [edited])
        var clean = original
        clean.notes[0] = replacingSlurs(first, [fresh])
        #expect(current.source == original.source)
        #expect(current.notes[0].sourceReference == first.sourceReference)
        #expect(current.notes[0].slurs[0].numberLevel.rawValue == "1")
        #expect(MusicXMLCurvePairing(notes: current.notes).spans.count == 1)
        let expected = try ScoreTimingScheduleBuilder().build(notes: clean.notes, performanceTimingEnabled: true)
        let actual = try ScoreTimingScheduleBuilder().build(notes: current.notes, performanceTimingEnabled: true)
        #expect(expected.entries[0].performedOffTick == 4800)
        #expect(actual == expected)
        #expect(actual.entries[0].performedOffTick == 4800)
        #expect(actual.entries[0].releasePolicy == .slurLegato)
    }

    @Test func parsedLeadingZeroLabelsDoNotSilentlyChangeLegato() throws {
        let distinct = try source(start: "01", stop: "1", includeTies: false)
        let same = try source(start: "01", stop: "01", includeTies: false)
        #expect(MusicXMLCurvePairing(notes: distinct.notes).spans.count == 1)
        #expect(MusicXMLCurvePairing(notes: distinct.notes, slurAssociation: .playback).spans.isEmpty)
        let unmatched = try ScoreTimingScheduleBuilder().build(notes: distinct.notes, performanceTimingEnabled: true)
        let matched = try ScoreTimingScheduleBuilder().build(notes: same.notes, performanceTimingEnabled: true)
        #expect(unmatched.entries[0].performedOffTick == 3840)
        #expect(matched.entries[0].performedOffTick == 4800)
        #expect(unmatched.entries[0].provenance.contains(.approximation(reason: "slur-start-without-stop-01")))
        #expect(unmatched.entries[1].provenance.contains(.approximation(reason: "slur-stop-without-start-1")))
        #expect(matched.entries[0].releasePolicy == .slurLegato)
    }

    @Test func typedTupletCurrentNumbersReachTheNeutralGroupingFact() {
        let cases: [(Int?, String?, String)] = [
            (2, "1", "2"), (1, "01", "1"), (16, " 01 ", "16"),
            (0, "1", "0"), (17, "1", "17"), (-1, "2", "-1"),
            (nil, "2", "1"), (nil, "", "1"), (nil, "group-A", "1"),
            (nil, nil, "1"), (2, nil, "2"), (2, "group-A", "2")
        ]
        for (value, raw, expected) in cases {
            let declaration = MusicXMLTuplet(role: .start, numberLevel: .init(value: value, rawValue: raw))
            #expect(MusicXMLCoreMapping.tuplet(declaration).groupID == expected)
            #expect(declaration.numberLevel.rawValue == raw)
        }
        let explicit = MusicXMLTuplet(role: .start, numberLevel: .init(value: 2, rawValue: "1"), matchingNumber: "01")
        #expect(MusicXMLCoreMapping.tuplet(explicit).groupID == "01")
        #expect(explicit.numberLevel.value == 2 && explicit.numberLevel.rawValue == "1")
    }

    @Test func explicitCurrentSlurLabelPreservesAnIntentionalLexicalGroup() throws {
        let original = try source(start: "01", stop: "01", includeTies: false)
        let first = try #require(original.notes.first)
        let declaration = try #require(first.slurs.first)
        let typed = MusicXMLSlur(sourceID: declaration.sourceID, role: .start,
            numberLevel: declaration.numberLevel, appearance: declaration.appearance)
        let explicit = MusicXMLSlur(sourceID: declaration.sourceID, role: .start,
            numberLevel: declaration.numberLevel, matchingNumber: declaration.matchingNumber,
            appearance: declaration.appearance)
        var typedScore = original
        typedScore.notes[0] = replacingSlurs(first, [typed])
        var preservedScore = original
        preservedScore.notes[0] = replacingSlurs(first, [explicit])
        let expected = try ScoreTimingScheduleBuilder().build(notes: original.notes, performanceTimingEnabled: true)
        let preserved = try ScoreTimingScheduleBuilder().build(notes: preservedScore.notes, performanceTimingEnabled: true)
        #expect(preservedScore.source == original.source && typedScore.source == original.source)
        #expect(expected.entries[0].performedOffTick == 4800)
        #expect(MusicXMLCurvePairing(notes: preservedScore.notes).spans.count == 1)
        #expect(MusicXMLCurvePairing(notes: typedScore.notes).spans.count == 1)
        #expect(MusicXMLCurvePairing(notes: typedScore.notes, slurAssociation: .playback).spans.isEmpty)
        #expect(preserved == expected)
        #expect(try ScoreTimingScheduleBuilder().build(notes: typedScore.notes, performanceTimingEnabled: true).entries[0].performedOffTick == 3840)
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
        <note attack="0.25"><pitch><step>D</step><octave>4</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff><notations>\(declarations("stop", stop))</notations></note>
        </measure></part></score-partwise>
        """.utf8))
    }

    private func replacingSlurs(_ note: MusicXMLNoteEvent, _ slurs: [MusicXMLSlur]) -> MusicXMLNoteEvent {
        .init(sourceID: note.sourceID, performedOccurrenceIndex: note.performedOccurrenceIndex,
            partID: note.partID, measureNumber: note.measureNumber, tick: note.tick,
            durationTicks: note.durationTicks, hasExplicitDuration: note.hasExplicitDuration,
            writtenPitch: note.writtenPitch, writtenRhythm: note.writtenRhythm, noteheadToken: note.noteheadToken,
            appearance: note.appearance, sourceReference: note.sourceReference, performance: note.performance,
            isRest: note.isRest, isMeasureRest: note.isMeasureRest, isPrintObjectVisible: note.isPrintObjectVisible,
            isChord: note.isChord, isGrace: note.isGrace, isCue: note.isCue, staffTypeToken: note.staffTypeToken,
            ties: note.ties, slurs: slurs, tuplets: note.tuplets, stem: note.stem, beams: note.beams,
            staff: note.staff, voice: note.voice, voiceToken: note.voiceToken, articulations: note.articulations,
            arpeggiates: note.arpeggiates, performanceNotations: note.performanceNotations, fingerings: note.fingerings)
    }
}
