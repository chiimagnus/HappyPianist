import Foundation
import MusicCore
@testable import ScorePerformance
@testable import MusicXML
@testable import ScorePreparation
@testable import HappyPianistAVP
import Testing

@Test
func professionalCorpusTimelinesPreserveReviewedPerformanceContracts() throws {
    for fixture in try PianoPerformanceCorpusFixtureLoader().load() {
        let performance = try makeCorpusPerformance(fixture)
        try assertFullTimelineContract(performance)
    }
}

@Test
func professionalCorpusHighRiskFixturesCloseEveryScheduledNote() async throws {
    let fixtures = try PianoPerformanceCorpusFixtureLoader().load().filter(isHighRiskFixture)
    guard fixtures.isEmpty == false else {
        throw CorpusPerformanceSnapshotError.violation(
            fixtureID: "corpus",
            requirementID: "P15-CORPUS-PERFORMANCE",
            detail: "no high-risk fixtures were selected"
        )
    }

    for fixture in fixtures {
        let performance = try makeCorpusPerformance(fixture)
        let range = try makeActiveRange(for: performance)
        let timeline = ScorePerformanceTimeline.build(
            plan: performance.plan,
            tempoMap: performance.tempoMap,
            handSelection: .both,
            activeRange: range,
            transportStartTick: range.tickRange.lowerBound
        )
        let expectedApproximations = PerformanceRangeStateResolver().resolve(
            plan: performance.plan,
            at: range.tickRange.lowerBound,
            handSelection: .both
        ).approximations
        try requirePerformance(
            timeline.rangeStartApproximations == expectedApproximations,
            fixture: fixture,
            detail: "active-range approximation provenance differs: \(PerformanceEventSnapshot().encodePerformanceContract(timeline))"
        )
        try requirePerformance(
            timeline.events.allSatisfy {
                $0.tick >= range.tickRange.lowerBound && $0.tick <= range.tickRange.upperBound
            },
            fixture: fixture,
            detail: "active range emitted an event outside \(range.tickRange)"
        )

        let sequenceBuilder = RecitalMIDISequenceBuilder()
        let schedule = ScorePerformanceTimeSchedule(timeline: timeline, tickToSeconds: performance.tempoMap.timeSeconds(atTick:), startTick: range.tickRange.lowerBound).channelEvents(tickToSeconds: performance.tempoMap.timeSeconds(atTick:), endTick: range.tickRange.upperBound)
        let sequence = try sequenceBuilder.buildSequence(from: schedule)
        try assertLoopClosesEveryScheduledNote(sequence.events, fixture: fixture)
    }
}

private struct CorpusPerformance {
    let fixture: PianoPerformanceCorpusFixture
    let plan: ScorePerformancePlan
    let tempoMap: ScoreTempoMap
    let timeline: ScorePerformanceTimeline
}

private enum CorpusPerformanceSnapshotError: Error, LocalizedError {
    case violation(fixtureID: String, requirementID: String, detail: String)
    case streamMismatch(fixtureID: String, requirementID: String, path: String, detail: String)

    var errorDescription: String? {
        switch self {
        case let .violation(fixtureID, requirementID, detail):
            "fixture=\(fixtureID) requirement=\(requirementID) violation=\(detail)"
        case let .streamMismatch(fixtureID, requirementID, path, detail):
            "fixture=\(fixtureID) requirement=\(requirementID) stream=\(path) mismatch=\(detail)"
        }
    }
}

private func makeCorpusPerformance(_ fixture: PianoPerformanceCorpusFixture) throws -> CorpusPerformance {
    let parsed = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(fileURL: fixture.url)
    let instruments = MusicXMLPianoInstrumentClassifier().classify(in: parsed)
    let includedPartIDs = Set(parsed.notes.map(\.partID))
    let primaryPartID = instruments.first?.memberPartIDs.first
        ?? parsed.notes.first?.partID
        ?? "P1"
    let performedOrder = MusicXMLStructureExpander().expandStructureIfPossible(
        score: parsed,
        primaryPartID: primaryPartID,
        includedPartIDs: includedPartIDs
    )
    let plan = makeTestScorePerformancePlan(
        from: performedOrder.score,
        performanceTimingEnabled: true
    )
    let wordsSemantics = MusicXMLWordsSemanticsInterpreter().interpret(
        wordsEvents: performedOrder.score.wordsEvents,
        tempoEvents: performedOrder.score.tempoEvents
    )
    let tempoMap = MusicXMLTempoAdapter.makeMap(
        tempoEvents: performedOrder.score.tempoEvents + wordsSemantics.derivedTempoEvents,
        tempoRamps: wordsSemantics.derivedTempoRamps,
        partID: includedPartIDs.sorted().first
    )
    let timeline = ScorePerformanceTimeline.build(
        plan: plan,
        tempoMap: tempoMap,
        handSelection: .both
    )
    return CorpusPerformance(
        fixture: fixture,
        plan: plan,
        tempoMap: tempoMap,
        timeline: timeline
    )
}

private func assertFullTimelineContract(_ performance: CorpusPerformance) throws {
    let fixture = performance.fixture
    let timeline = performance.timeline
    let transport = PerformanceTransportReducer().reduce(notes: performance.plan.noteEvents.map { note in
        PerformanceTransportReducer.Note(
            eventID: note.id,
            midiNote: note.midiNote,
            velocity: note.velocity,
            onTick: note.performedOnTick,
            offTick: note.performedOffTick
        )
    })
    let expectedNotes = transport.commands.map { command in
        let kind: ExpectedTimelineEventKind = switch command.kind {
        case let .noteOn(velocity):
            .noteOn(midi: command.midiNote, velocity: velocity)
        case .noteOff:
            .noteOff(midi: command.midiNote)
        }
        return ExpectedTimelineEvent(
            sourceEventID: command.eventID.description,
            tick: command.tick,
            kind: kind
        )
    }
    let actualNotes = timeline.events.compactMap { event -> ExpectedTimelineEvent? in
        switch event.kind {
        case let .noteOn(midi, velocity):
            ExpectedTimelineEvent(sourceEventID: event.sourceEventID, tick: event.tick, kind: .noteOn(midi: midi, velocity: velocity))
        case let .noteOff(midi):
            ExpectedTimelineEvent(sourceEventID: event.sourceEventID, tick: event.tick, kind: .noteOff(midi: midi))
        case .pauseSeconds, .controlChange, .tempo:
            nil
        }
    }
    try requirePerformance(actualNotes == expectedNotes, fixture: fixture, detail: "note IDs, on/off, velocity, or order changed")

    for (index, tempo) in performance.plan.tempoEvents.enumerated() {
        let sourceEventID = tempo.sourceDirectionID?.description
            ?? "tempo:\(tempo.performedOccurrenceIndex):\(tempo.tick):\(index)"
        try requirePerformance(
            timeline.events.contains { event in
                guard event.sourceEventID == sourceEventID, event.tick == tempo.tick,
                      case let .tempo(quarterBPM, endTick, endQuarterBPM) = event.kind
                else { return false }
                return quarterBPM == tempo.quarterBPM
                    && endTick == tempo.endTick
                    && endQuarterBPM == tempo.endQuarterBPM
            },
            fixture: fixture,
            detail: "missing tempo event \(sourceEventID)"
        )
    }
    for (index, controller) in performance.plan.controllerEvents.enumerated() {
        let sourceEventID = controller.sourceDirectionID?.description
            ?? "controller:\(controller.performedOccurrenceIndex):\(controller.tick):\(index)"
        try requirePerformance(
            timeline.events.contains { event in
                guard event.sourceEventID == sourceEventID, event.tick == controller.tick,
                      case let .controlChange(number, value) = event.kind
                else { return false }
                return number == controller.controllerNumber && value == controller.value
            },
            fixture: fixture,
            detail: "missing controller event \(sourceEventID)"
        )
    }
    for annotation in performance.plan.annotations where annotation.kind == .pause {
        try requirePerformance(
            timeline.events.contains { event in
                guard event.tick == annotation.tick, case .pauseSeconds = event.kind else { return false }
                return true
            },
            fixture: fixture,
            detail: "missing pause annotation at tick \(annotation.tick)"
        )
    }
    try requirePerformance(
        timeline.events.enumerated().allSatisfy { index, event in
            event.id == index && (index == 0 || timeline.events[index - 1].tick <= event.tick)
        },
        fixture: fixture,
        detail: "timeline event IDs or tick order are not canonical"
    )
}

private enum ExpectedTimelineEventKind: Equatable {
    case noteOn(midi: Int, velocity: UInt8)
    case noteOff(midi: Int)
}

private struct ExpectedTimelineEvent: Equatable {
    let sourceEventID: String?
    let tick: Int
    let kind: ExpectedTimelineEventKind
}

private func makeActiveRange(for performance: CorpusPerformance) throws -> ScorePerformanceRange {
    let fixture = performance.fixture
    let onsetTicks = Set(performance.plan.noteEvents.filter { (21...108).contains($0.midiNote) }.map(\.performedOnTick)).sorted()
    guard onsetTicks.isEmpty == false else {
        throw CorpusPerformanceSnapshotError.violation(
            fixtureID: fixture.id,
            requirementID: requirementID(for: fixture),
            detail: "cannot create active range without playable score notes"
        )
    }
    let lastTick = [
        performance.plan.noteEvents.map(\.performedOffTick).max() ?? 1,
        performance.plan.tempoEvents.map(\.tick).max() ?? 1,
        performance.plan.controllerEvents.map(\.tick).max() ?? 1,
        performance.plan.annotations.map(\.tick).max() ?? 1,
    ].max() ?? 1
    guard lastTick > 1 else {
        throw CorpusPerformanceSnapshotError.violation(
            fixtureID: fixture.id,
            requirementID: requirementID(for: fixture),
            detail: "fixture has no seekable performance interval"
        )
    }
    let resolver = PerformanceRangeStateResolver()
    let startTick = onsetTicks
        .first { $0 > 0 && resolver.resolve(plan: performance.plan, at: $0, handSelection: .both).approximations.isEmpty == false }
        ?? onsetTicks.first(where: { $0 > 0 })
        ?? max(1, lastTick / 2)
    let endTick = max(startTick + 1, lastTick)
    return ScorePerformanceRange(tickRange: startTick ..< endTick)
}

private func isHighRiskFixture(_ fixture: PianoPerformanceCorpusFixture) -> Bool {
    let highRiskTags: Set = [
        "autoplay", "fermata", "held-note", "measure-identity", "pedal", "polyphony", "range-start",
        "repeat", "repeats", "repedal", "retrigger", "sustain-latched-note", "tempo", "unison",
    ]
    return highRiskTags.isDisjoint(with: fixture.semanticTags) == false
}

private func assertLoopClosesEveryScheduledNote(
    _ events: [ScorePerformanceChannelEvent],
    fixture: PianoPerformanceCorpusFixture
) throws {
    for (index, event) in events.enumerated() {
        guard case .noteOn = event.kind, let sourceEventID = event.sourceEventID else { continue }
        try requirePerformance(
            events.dropFirst(index + 1).contains { later in
                guard later.sourceEventID == sourceEventID, case .noteOff = later.kind else { return false }
                return true
            },
            fixture: fixture,
            detail: "loop sequence left note \(sourceEventID) open"
        )
    }
}

private func requireSameEventStream(
    expected: String,
    actual: String,
    fixture: PianoPerformanceCorpusFixture,
    path: String
) throws {
    guard expected == actual else {
        throw CorpusPerformanceSnapshotError.streamMismatch(
            fixtureID: fixture.id,
            requirementID: requirementID(for: fixture),
            path: path,
            detail: firstSnapshotDifference(expected: expected, actual: actual)
        )
    }
}

private func requirePerformance(
    _ condition: @autoclosure () -> Bool,
    fixture: PianoPerformanceCorpusFixture,
    detail: String
) throws {
    guard condition() else {
        throw CorpusPerformanceSnapshotError.violation(
            fixtureID: fixture.id,
            requirementID: requirementID(for: fixture),
            detail: detail
        )
    }
}

private func requirementID(for fixture: PianoPerformanceCorpusFixture) -> String {
    "P15-CORPUS-PERFORMANCE-\(fixture.id)"
}

private func firstSnapshotDifference(expected: String, actual: String) -> String {
    let expectedLines = expected.split(separator: "\n", omittingEmptySubsequences: false)
    let actualLines = actual.split(separator: "\n", omittingEmptySubsequences: false)
    let count = max(expectedLines.count, actualLines.count)
    for index in 0 ..< count {
        let expectedLine = index < expectedLines.count ? expectedLines[index] : "<none>"
        let actualLine = index < actualLines.count ? actualLines[index] : "<none>"
        if expectedLine != actualLine {
            return "line=\(index) expected=\(expectedLine) actual=\(actualLine)"
        }
    }
    return "unknown"
}
