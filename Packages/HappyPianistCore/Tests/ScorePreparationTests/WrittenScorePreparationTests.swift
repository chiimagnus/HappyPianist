import CryptoKit
import Foundation
import MusicCore
import MusicXML
import ScorePerformance
import ScorePreparation
import Testing

@Suite
struct WrittenScorePreparationTests {
    struct WrittenOnlyCase: Sendable {
        let name: String
        let note: String
        let isRest: Bool
        let isCue: Bool
        let isGrace: Bool
        let pitch: ScoreWrittenPitch?
        let fallbackReasons: [ScoreNotationProjection.Fallback.Reason]

        static let all: [Self] = [
            .init(name: "all-rest", note: "<rest/><duration>1</duration><type>quarter</type>",
                isRest: true, isCue: false, isGrace: false, pitch: nil, fallbackReasons: []),
            .init(name: "cue-only", note: "<cue/><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type>",
                isRest: false, isCue: true, isGrace: false, pitch: .init(step: "C", octave: 4), fallbackReasons: []),
            .init(name: "quarter-tone", note: "<pitch><step>C</step><alter>0.5</alter><octave>4</octave></pitch><duration>1</duration><type>quarter</type>",
                isRest: false, isCue: false, isGrace: false, pitch: .init(step: "C", octave: 4, alter: 0.5), fallbackReasons: []),
            .init(name: "outside-piano", note: "<pitch><step>C</step><octave>9</octave></pitch><duration>1</duration><type>quarter</type>",
                isRest: false, isCue: false, isGrace: false, pitch: .init(step: "C", octave: 9), fallbackReasons: []),
            .init(name: "unresolved-grace", note: "<grace/><pitch><step>C</step><octave>4</octave></pitch>",
                isRest: false, isCue: false, isGrace: true, pitch: .init(step: "C", octave: 4),
                fallbackReasons: [.unresolvedNoteType]),
        ]
    }

    @Test(arguments: WrittenOnlyCase.all)
    func writtenPreparationRetainsPaperFactsWithoutPerformanceEligibility(fixture: WrittenOnlyCase) async throws {
        let bytes = Data(writtenScore(note: fixture.note).utf8)
        let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: bytes)
        let songID = UUID()
        let prepared = try await ScorePreparationService().prepareWritten(songID: songID, parsedScore: source)
        let projection = prepared.notationProjection
        let note = try #require(projection.sourceNotes.first)
        #expect(prepared.identity.songID == songID)
        #expect(prepared.identity.scoreRevision == SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined())
        #expect(prepared.sourceScore.source?.originalData == bytes)
        #expect(prepared.logicalInstrument.memberPartIDs == ["P1"])
        #expect(prepared.structuralPartID == "P1")
        #expect(prepared.measureSpans.count == 1)
        #expect(projection.sourceNotes.count == 1)
        #expect(note.isRest == fixture.isRest)
        #expect(note.isCue == fixture.isCue)
        #expect(note.isGrace == fixture.isGrace)
        #expect(note.writtenPitch == fixture.pitch)
        #expect(projection.fallbacks.map(\.reason) == fixture.fallbackReasons)
        let occurrence = try #require(projection.performedOccurrences.first)
        #expect(projection.performedOccurrences.count == 1)
        #expect(occurrence.id.occurrenceIndex == 0)
        #expect(occurrence.sourceNoteID == note.id)
        #expect(occurrence.writtenOnTick == note.writtenOnTick)
        #expect(occurrence.performanceEventIDs.isEmpty)
        #expect(occurrence.handAssignment.hand == .unknown)
        if fixture.name == "quarter-tone" {
            #expect(ScoreAccidentalKind(alter: try #require(note.writtenPitch?.alter)) == .quarterSharp)
        }
        if fixture.isGrace {
            #expect(note.writtenRhythm?.resolvedNoteType == nil)
        }
    }

    @Test
    func writtenAndAssociatedProjectionsPreserveSourceAndDerivedDiagnosticsOnce() async throws {
        let note = """
        <pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type>
        <notations><other-notation type="single">unsupported-source</other-notation><non-arpeggiate type="top"/></notations>
        """
        let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter)
            .parse(data: Data(writtenScore(note: note).utf8))
        let service = ScorePreparationService()
        let songID = UUID()
        let written = try await service.prepareWritten(songID: songID, parsedScore: source)
        let projection = written.notationProjection
        #expect(projection.fallbacks.map(\.reason) == [.unsupportedPerformanceNotation, .invalidNonArpeggiateEndpoint])
        #expect(projection.fallbacks.map(\.kind) == [.mark, .mark])
        #expect(projection.fallbacks.allSatisfy { $0.sourceID == projection.sourceNotes.first?.id })

        let input = try await service.preparePerformanceSource(songID: songID, parsedScore: source, options: .written)
        let facts = try input.preparePerformance(handAssignments: [:])
        let performed = try facts.project(performancePlan: facts.performancePlan)
        #expect(performed.writtenNotationProjection == projection)
        #expect(performed.notationProjection.sourceNotes == projection.sourceNotes)
        #expect(performed.notationProjection.fallbacks == projection.fallbacks)
        #expect(performed.notationProjection.performedOccurrences.first?.performanceEventIDs.isEmpty == false)
    }

    @Test
    func writtenPreparationDoesNotExpandRepeatsOrInventHandAssignments() async throws {
        let note = """
        <pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type>
        <notations><technical><fingering hand="right">2</fingering></technical></notations>
        """
        let xml = writtenScore(note: note, ending: "<barline location=\"right\"><repeat direction=\"backward\"/></barline>")
        let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        let service = ScorePreparationService()
        let songID = UUID()
        let written = try await service.prepareWritten(songID: songID, parsedScore: source)
        #expect(written.measureSpans.count == 1)
        #expect(written.notationProjection.sourceNotes.count == 1)
        #expect(written.notationProjection.sourceNotes.first?.fingerings.count == 1)
        #expect(written.notationProjection.performedOccurrences.map(\.handAssignment.hand) == [.unknown])

        let input = try await service.preparePerformanceSource(songID: songID, parsedScore: source, options: .referencePlayback)
        let facts = try input.preparePerformance(handAssignments: [:])
        let performed = try facts.project(performancePlan: facts.performancePlan)
        #expect(performed.measureSpans.count == 2)
        #expect(performed.notationProjection.performedOccurrences.map(\.id.occurrenceIndex) == [0, 1])
        #expect(performed.writtenNotationProjection == written.notationProjection)
        #expect(performed.notationProjection.sourceNotes == written.notationProjection.sourceNotes)
    }

    @Test(arguments: [480, 960])
    func preparationDoesNotMisinterpretIndependentSDKTimebase(resolution: Int) async throws {
        let note = "<pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type>"
        let bytes = Data(writtenScore(note: note).utf8)
        let source = try MusicXMLParser(ticksPerQuarter: resolution).parse(data: bytes)
        #expect(source.notes.first?.durationTicks == resolution)
        let service = ScorePreparationService()
        let songID = UUID()
        let error = ScorePreparationError.unexpected(stage: "musicXMLTimebase",
            reason: "Expected \(ScoreTimebase.ticksPerQuarter) ticks per quarter, got \(resolution).")
        await #expect(throws: error) {
            _ = try await service.prepareWritten(songID: songID, parsedScore: source)
        }
        for options in [ScorePreparationOptions.written, .r1ReferencePlayback] {
            await #expect(throws: error) {
                _ = try await service.preparePerformanceSource(songID: songID, parsedScore: source, options: options)
            }
        }
        let canonical = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: bytes)
        let input = try await service.preparePerformanceSource(songID: songID, parsedScore: canonical, options: .written)
        let facts = try input.preparePerformance(handAssignments: [:])
        #expect(facts.performancePlan.resolution.ticksPerQuarter == ScoreTimebase.ticksPerQuarter)
        let event = try #require(facts.performancePlan.noteEvents.first)
        #expect(event.writtenOffTick - event.writtenOnTick == ScoreTimebase.ticksPerQuarter)
    }

    @Test
    func projectionRejectsPerformanceFromAnotherSource() async throws {
        let service = ScorePreparationService()
        let songID = UUID()
        func prepare(step: String) async throws -> ScorePerformancePreparation {
            let note = "<pitch><step>\(step)</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type>"
            let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter)
                .parse(data: Data(writtenScore(note: note).utf8))
            let input = try await service.preparePerformanceSource(songID: songID, parsedScore: source, options: .written)
            return try input.preparePerformance(handAssignments: [:])
        }
        let first = try await prepare(step: "C")
        let other = try await prepare(step: "G")
        #expect(first.performancePlan.sourceScoreIdentity != other.performancePlan.sourceScoreIdentity)
        #expect(first.performancePlan.noteEvents.map(\.midiNote) == [60])
        #expect(other.performancePlan.noteEvents.map(\.midiNote) == [67])
        let valid = try first.project(performancePlan: first.performancePlan)
        #expect(valid.performancePlan == first.performancePlan)
        let source = first.performancePlan
        let differentNotesWithSameSource = ScorePerformancePlan(
            id: source.id, sourceScoreIdentity: source.sourceScoreIdentity, order: source.order,
            resolution: source.resolution, noteEvents: other.performancePlan.noteEvents,
            tempoEvents: source.tempoEvents, controllerEvents: source.controllerEvents,
            annotations: source.annotations, approximations: source.approximations,
            physicalKeyPlan: source.physicalKeyPlan)
        for plan in [other.performancePlan, differentNotesWithSameSource] {
            #expect(throws: ScorePreparationError.self) {
                _ = try first.project(performancePlan: plan)
            }
        }
    }

    @Test
    func writtenPreparationKeepsMultiplePianosAmbiguous() async throws {
        let note = "<note><rest/><duration>1</duration><type>quarter</type></note>"
        let xml = """
        <score-partwise><part-list>
        <score-part id="P1"><part-name>Piano 1</part-name></score-part>
        <score-part id="P2"><part-name>Piano 2</part-name></score-part>
        </part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions></attributes>\(note)</measure></part>
        <part id="P2"><measure number="1"><attributes><divisions>1</divisions></attributes>\(note)</measure></part>
        </score-partwise>
        """
        let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        do {
            _ = try await ScorePreparationService().prepareWritten(songID: UUID(), parsedScore: source)
            Issue.record("A static caller must resolve an ambiguous score instead of silently selecting a piano.")
        } catch let error as ScorePreparationError {
            guard case let .unexpected(stage, reason) = error else {
                Issue.record("Unexpected selection failure: \(error)")
                return
            }
            #expect(stage == "musicXMLPartSelection")
            #expect(reason.contains("P1"))
            #expect(reason.contains("P2"))
        }
    }

    @Test(arguments: ["ordinary.musicxml", "malformed.musicxml", "invalid.mxl"])
    func preCancelledWrittenPreparationStopsBeforeFileOrFormatWork(name: String) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: name)
        let contents = name == "ordinary.musicxml"
            ? writtenScore(note: "<rest/><duration>1</duration><type>quarter</type>") : "invalid-input"
        try Data(contents.utf8).write(to: url)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await ScorePreparationService().prepareWritten(songID: UUID(), from: url)
        }
        await #expect(throws: CancellationError.self) { _ = try await task.value }
    }
}

private func writtenScore(note: String, ending: String = "") -> String {
    """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>1</divisions></attributes><note>\(note)</note>\(ending)</measure></part>
    </score-partwise>
    """
}
