import Foundation
import MusicCore
import MusicXML
import ScorePerformance
@testable import PianoNotation
@testable import ScorePreparation
import Testing

extension GrandStaffUnpitchedIntegrationTests {
    struct DisplayCase: Sendable {
        let name: String
        let lines: Int
        let staff: Int
        let clef: String
        let display: String
        let expected: Int
        let inkPercent: Int
        static let all: [Self] = [
            .init(name: "zero-lines", lines: 0, staff: 1, clef: "<sign>none</sign>", display: "", expected: 0, inkPercent: 100),
            .init(name: "one-line", lines: 1, staff: 1, clef: "<sign>G</sign><line>2</line>", display: "", expected: 0, inkPercent: 50),
            .init(name: "nine-lines", lines: 9, staff: 1, clef: "<sign>G</sign><line>2</line>", display: "", expected: 8, inkPercent: 150),
            .init(name: "bass-D5", lines: 5, staff: 2, clef: "<sign>F</sign><line>4</line>", display: "<display-step>D</display-step><display-octave>5</display-octave>", expected: 18, inkPercent: 100),
            .init(name: "alto-D5", lines: 5, staff: 3, clef: "<sign>C</sign><line>3</line>", display: "<display-step>D</display-step><display-octave>5</display-octave>", expected: 12, inkPercent: 100),
            .init(name: "percussion-D5", lines: 1, staff: 2, clef: "<sign>percussion</sign>", display: "<display-step>D</display-step><display-octave>5</display-octave>", expected: 6, inkPercent: 100),
            .init(name: "zero-notation", lines: 5, staff: 1, clef: "<sign>G</sign><line>2</line>", display: "", expected: 4, inkPercent: 0)
        ]
    }

    @Test(arguments: DisplayCase.all, [false, true])
    func unpitchedPositionUsesActiveStaffClefAndIndependentSize(fixture: DisplayCase, timewise: Bool) async throws {
        let body = """
        <attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time><staves>\(fixture.staff)</staves><clef number="\(fixture.staff)">\(fixture.clef)</clef><staff-details number="\(fixture.staff)"><staff-lines>\(fixture.lines)</staff-lines><staff-size scaling="\(fixture.inkPercent)">75</staff-size></staff-details></attributes>
        <note color="#FF0000"><unpitched>\(fixture.display)</unpitched><duration>1</duration><voice>2</voice><type>quarter</type><stem>up</stem><notehead>x</notehead><staff>\(fixture.staff)</staff></note>
        """
        let value = try await snapshot(UnpitchedNotationFixtures.document([body], timewise: timewise),
            name: "position-\(fixture.name)-\(timewise ? "timewise" : "partwise")")
        let source = try #require(value.written.notationProjection.sourceNotes.first)
        #expect(source.writtenPitch == nil)
        #expect(source.unpitched != nil)
        #expect(source.staff == fixture.staff)
        #expect(value.written.notationProjection.fallbacks.isEmpty)
        #expect(value.written.notationProjection.performedOccurrences.allSatisfy { $0.performanceEventIDs.isEmpty })
        if fixture.inkPercent == 0 {
            #expect(value.layout.items.isEmpty)
            #expect(value.scroll.red == 0)
            #expect(value.paperRed == 0)
        } else {
            let item = try #require(value.layout.items.first)
            #expect(item.staffStep == fixture.expected)
            #expect(item.staffNumber == fixture.staff)
            #expect(item.voice == 2)
            #expect(value.scroll.red > 0)
            #expect(value.paperRed > 0)
        }
    }

    @Test(arguments: ["<display-step>D</display-step>",
                      "<display-step>d</display-step><display-octave>5</display-octave>",
                      "<display-step>D</display-step><display-octave>\u{a0}5</display-octave>"], [false, true])
    func unpitchedInvalidDisplayRetainsDiagnosticAndRecovers(content: String, timewise: Bool) async throws {
        let label = content.contains("\u{a0}") ? "nbsp" : content.contains(">d<") ? "case" : "incomplete"
        let body = """
        <note color="#FF0000"><unpitched>\(content)</unpitched><duration>1</duration><type>quarter</type><notehead>x</notehead></note>
        <note color="#0000FF"><unpitched/><duration>1</duration><type>quarter</type><notehead>x</notehead></note>
        """
        let value = try await snapshot(UnpitchedNotationFixtures.score(body: body, timewise: timewise),
            name: "invalid-\(label)-\(timewise ? "timewise" : "partwise")", tick: ScoreTimebase.ticksPerQuarter)
        let source = value.written.notationProjection.sourceNotes
        #expect(source.count == 2)
        #expect(source[0].unpitched == .unsupported)
        #expect(source[1].unpitched == .staffMiddle)
        #expect(value.source.notes[0].unpitched?.position == nil)
        #expect(value.source.notes[0].unpitched?.sourceReference != nil)
        #expect(source.allSatisfy { $0.writtenPitch == nil })
        let failure = try #require(value.written.notationProjection.fallbacks.first)
        #expect(value.written.notationProjection.fallbacks.count == 1)
        #expect(failure.sourceID == source[0].id)
        #expect(failure.kind == .unpitched)
        #expect(failure.reason == .invalidUnpitchedDisplayPosition)
        #expect(failure.placeholderPolicy == .reserveRhythmicSpace)
        #expect(value.layout.items.count == 1)
        #expect(value.layout.items.first?.id == value.written.notationProjection.performedOccurrences[1].id.description)
        #expect(value.layout.items.first?.staffStep == 4)
        #expect(value.scroll.red == 0)
        #expect(value.paperRed == 0)
        #expect(value.scroll.blue > 0)
    }

    @Test(arguments: [false, true])
    func unpitchedRepeatedOwnersKeepChordGraceCueRestAndLocalStaff(timewise: Bool) async throws {
        let root = timewise ? "timewise" : "partwise"
        let actual = try await snapshot(UnpitchedNotationFixtures.repeated(timewise: timewise),
            name: "repeat-\(root)-actual", tick: ScoreTimebase.ticksPerQuarter)
        let hidden = try await snapshot(UnpitchedNotationFixtures.repeated(timewise: timewise, hidden: true),
            name: "repeat-\(root)-hidden", tick: ScoreTimebase.ticksPerQuarter)
        let projected = actual.written.notationProjection
        #expect(projected.sourceNotes.count == 8)
        #expect(projected.sourceNotes.filter { $0.unpitched != nil }.count == 5)
        #expect(projected.sourceNotes[1].isGrace)
        #expect(projected.sourceNotes[2].chordID == projected.sourceNotes[3].chordID)
        #expect(projected.sourceNotes[4].isCue)
        #expect(projected.sourceNotes[7].isRest)
        let performed = try await performance(actual.source)
        let control = try await performance(hidden.source)
        #expect(performed.performancePlan.noteEvents.map(\.midiNote) == [60, 64, 60, 64])
        #expect(performed.performancePlan.noteEvents == control.performancePlan.noteEvents)
        #expect(performed.performancePlan.controllerEvents == control.performancePlan.controllerEvents)
        #expect(performed.performancePlan.tempoEvents == control.performancePlan.tempoEvents)
        #expect(performed.performancePlan.annotations == control.performancePlan.annotations)
        #expect(performed.performancePlan.approximations == control.performancePlan.approximations)
        #expect(performed.performancePlan.physicalKeyPlan == control.performancePlan.physicalKeyPlan)
        #expect(performed.notationProjection.sourceNotes == projected.sourceNotes)
        #expect(performed.notationProjection.performedOccurrences.count == 16)
        let unpitchedIDs = Set(projected.sourceNotes.filter { $0.unpitched != nil }.map(\.id))
        let visits = performed.notationProjection.performedOccurrences.filter { unpitchedIDs.contains($0.sourceNoteID) }
        #expect(visits.count == 10)
        #expect(visits.allSatisfy { $0.performanceEventIDs.isEmpty })
        for note in projected.sourceNotes {
            let owned = performed.notationProjection.performedOccurrences.filter { $0.sourceNoteID == note.id }
            #expect(owned.count == 2)
            #expect(Set(owned.map(\.id.occurrenceIndex)).count == 2)
        }
        let targetID = ScoreSourceNoteID(partID: "P1", sourceMeasureIndex: 2,
            sourceMeasureNumberToken: "2", staff: 2, voice: 2, sourceOrdinal: 0)
        let target = try #require(visits.last { $0.sourceNoteID == targetID })
        let prepared = GrandStaffNotationLayoutService().prepare(input: .init(
            projection: performed.notationProjection, measureSpans: performed.measureSpans))
        let timeline = try #require(performed.attributeTimeline)
        let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
            size: .init(width: 1200, height: 800), lineSpacing: 16, prepared: prepared, overlay: .empty,
            context: .init(attributeTimeline: timeline, atTick: target.writtenOnTick),
            focusedHand: nil, scrollTick: Double(target.writtenOnTick))
        let item = try #require(presentation.notationLayout.items.first { $0.id == target.id.description })
        #expect(item.staffNumber == 2)
        #expect(item.staffStep == 0)
        let export = ProcessInfo.processInfo.environment["HAPPYPIANIST_UNPITCHED_EVIDENCE"]
            .map { URL(fileURLWithPath: $0).appendingPathComponent("repeat-\(root)-performed-canvas.png") }
        let ink = try notationRasterInk(presentation, exportURL: export)
        #expect(ink.red > 0)
        #expect(actual.scroll.red > 0)
        #expect(actual.paperRed > 0)
        #expect(hidden.scroll.red == 0)
        #expect(hidden.paperRed == 0)
    }

    @Test(arguments: ["sharp", "other", "not-an-accidental"], [false, true])
    func unpitchedExplicitAccidentalPreservesCanonicalAndInvalidTokenDiagnostic(token: String, timewise: Bool) async throws {
        let xml = UnpitchedNotationFixtures.components(timewise: timewise)
            .replacingOccurrences(of: "<accidental color=", with: "<accidental smufl=\"accidentalSharp\" color=")
            .replacingOccurrences(of: ">sharp</accidental>", with: ">\(token)</accidental>")
        let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        let written = try await ScorePreparationService().prepareWritten(songID: UUID(), parsedScore: source)
        let note = written.notationProjection.sourceNotes[1]
        #expect(source.notes[1].appearance.accidental.rawToken == token)
        #expect(note.writtenPitch == nil)
        let layout = GrandStaffNotationLayoutService().makeLayout(
            projection: written.notationProjection, measureSpans: written.measureSpans,
            viewportWidthStaffSpaces: 120, scrollTick: Double(ScoreTimebase.ticksPerQuarter))
        let item = try #require(layout.items.first { $0.tick == ScoreTimebase.ticksPerQuarter })
        #expect(item.displayedAccidental?.written ==
            ScoreWrittenAccidental(kind: .sharp, smuflName: "accidentalSharp"))
        #expect(item.displayedAccidental?.alter == nil)
        let diagnostics = written.notationProjection.fallbacks.filter { $0.sourceID == note.id }
        #expect(diagnostics.map(\.reason) == (token == "not-an-accidental" ? [.unsupportedAccidentalToken] : []))
    }
}
