@testable import MusicXML
import MusicCore
import ScorePerformance
@testable import ScorePreparation
@testable import HappyPianistAVP
import Testing

@Test
func notationAnchorsKeepReleaseGapAndRepeatedIdentity() {
    let score = MusicXMLScore(ticksPerQuarter: ScoreTimebase.ticksPerQuarter, notes: [
        makeNote(tick: 0, duration: 2, pitch: .init(step: "C", octave: 4, alter: 0)),
        makeRest(tick: 2, duration: 2),
        makeNote(tick: 4, duration: 2, pitch: .init(step: "C", octave: 4, alter: 0)),
    ])
    let plan = makeTestScorePerformancePlan(from: score)

    let schedule = notationSchedule(plan: plan)
    #expect(plan.noteEvents.map(\.midiNote) == [60, 60])
    #expect(plan.noteEvents[0].id != plan.noteEvents[1].id)
    #expect(schedule.notationAnchors.map(\.tick) == [0, 2, 4, 6])
    #expect(plan.noteEvents.allSatisfy { !($0.performedOnTick <= 2 && 2 < $0.performedOffTick) })
}

@Test
func notationAnchorsKeepTieWithoutContinuationAttack() throws {
    let score = MusicXMLScore(ticksPerQuarter: ScoreTimebase.ticksPerQuarter, notes: [
        makeNote(tick: 0, duration: 2, pitch: .init(step: "C", octave: 4, alter: 0), ties: [makeTie("start")]),
        makeNote(tick: 2, duration: 2, pitch: .init(step: "C", octave: 4, alter: 0), ties: [makeTie("stop")]),
    ])
    let plan = makeTestScorePerformancePlan(from: score)

    let schedule = notationSchedule(plan: plan)
    let event = try #require(plan.noteEvents.first)
    #expect(plan.noteEvents.count == 1 && event.midiNote == 60)
    #expect(schedule.notationAnchors.map(\.tick) == [0, 4])
    #expect(schedule.orderedScheduledEvents.filter { if case .noteOn = $0.event.kind { true } else { false } }
        .map(\.event.sourceEventID) == [event.id.description])
}

@Test
func notationAnchorsDeduplicateChordTicksAndKeepOccurrences() {
    let score = MusicXMLScore(ticksPerQuarter: ScoreTimebase.ticksPerQuarter, notes: [
        makeNote(tick: 0, duration: 2, pitch: .init(step: "C", octave: 4, alter: 0)),
        makeNote(tick: 0, duration: 2, pitch: .init(step: "E", octave: 4, alter: 0), isChord: true),
        makeNote(tick: 0, duration: 2, pitch: .init(step: "G", octave: 4, alter: 0), isChord: true),
    ])
    let plan = makeTestScorePerformancePlan(from: score)

    let schedule = notationSchedule(plan: plan)
    #expect(plan.noteEvents.map(\.midiNote) == [60, 64, 67])
    #expect(Set(plan.noteEvents.map(\.id)).count == 3)
    #expect(schedule.notationAnchors.map(\.tick) == [0, 2])
}

@Test
func notationAnchorsKeepSamePitchHandsAndSourceIdentities() throws {
    let score = MusicXMLScore(ticksPerQuarter: ScoreTimebase.ticksPerQuarter, notes: [
        makeNote(tick: 0, duration: 2, pitch: .init(step: "C", octave: 4, alter: 0), staff: 1, voice: 1),
        makeNote(tick: 0, duration: 2, pitch: .init(step: "C", octave: 4, alter: 0), isChord: true, staff: 2, voice: 2),
    ])
    let rightID = try #require(score.notes[0].sourceID.map(MusicXMLCoreMapping.noteID))
    let leftID = try #require(score.notes[1].sourceID.map(MusicXMLCoreMapping.noteID))
    let plan = makeTestScorePerformancePlan(from: score, handAssignments: [
        rightID: ScoreHandAssignment(hand: .right, provenance: .score),
        leftID: ScoreHandAssignment(hand: .left, provenance: .score),
    ])

    let schedule = notationSchedule(plan: plan)
    #expect(plan.noteEvents.count == 2)
    #expect(Set(plan.noteEvents.map(\.staff)) == [1, 2])
    #expect(Set(plan.noteEvents.map(\.handAssignment.hand)) == [.right, .left])
    #expect(Set(plan.noteEvents.map(\.id)).count == 2)
    #expect(schedule.notationAnchors.map(\.tick) == [0, 2])
    let noteEventIDs = schedule.orderedScheduledEvents.compactMap { positioned in
        switch positioned.event.kind {
        case .noteOn, .noteOff: positioned.event.sourceEventID
        case .tempo, .pauseSeconds, .controlChange: nil
        }
    }
    #expect(Set(noteEventIDs) == Set(plan.noteEvents.map(\.id.description)))
}

@Test
func notationAnchorsPreserveEverySamePitchVoiceRelease() throws {
    let score = MusicXMLScore(ticksPerQuarter: ScoreTimebase.ticksPerQuarter, notes: [
        makeNote(tick: 0, duration: 2, pitch: .init(step: "C", octave: 4, alter: 0), staff: 1, voice: 1),
        makeNote(tick: 0, duration: 3, pitch: .init(step: "C", octave: 4, alter: 0), isChord: true, staff: 1, voice: 2),
    ])
    let plan = makeTestScorePerformancePlan(from: score)

    let schedule = notationSchedule(plan: plan)
    #expect(plan.noteEvents.count == 2)
    #expect(Set(plan.noteEvents.map(\.voice)) == [1, 2])
    #expect(Set(plan.noteEvents.map(\.performedOffTick)) == [2, 3])
    #expect(schedule.notationAnchors.map(\.tick) == [0, 2, 3])
    let releases = schedule.orderedScheduledEvents.filter { if case .noteOff = $0.event.kind { true } else { false } }
    #expect(releases.map(\.event.tick) == [2, 3])
    #expect(Set(releases.compactMap(\.event.sourceEventID)).count == 2)
}

@Test
func notationAnchorsUseArticulatedLogicalOffTick() throws {
    let score = MusicXMLScore(ticksPerQuarter: ScoreTimebase.ticksPerQuarter, notes: [
        makeNote(tick: 0, duration: 480, pitch: .init(step: "C", octave: 4, alter: 0), articulations: [.staccato]),
    ])
    let plan = makeTestScorePerformancePlan(from: score)

    let schedule = notationSchedule(plan: plan)
    let event = try #require(plan.noteEvents.first)
    #expect(event.performedOffTick == 240)
    #expect(schedule.notationAnchors.map(\.tick) == [0, event.performedOffTick])
}

@Test
func notationAnchorsUseExplicitPerformanceTiming() throws {
    let score = MusicXMLScore(ticksPerQuarter: ScoreTimebase.ticksPerQuarter, notes: [
        makeNote(tick: 0, duration: 480, pitch: .init(step: "C", octave: 4, alter: 0), attackTicks: 12, releaseTicks: 8),
    ])
    let plan = makeTestScorePerformancePlan(from: score, performanceTimingEnabled: true)

    let schedule = notationSchedule(plan: plan)
    let event = try #require(plan.noteEvents.first)
    #expect(event.performedOnTick == 12 && event.performedOffTick == 488)
    #expect(schedule.notationAnchors.map(\.tick) == [event.performedOnTick, event.performedOffTick])
}

@Test
func notationAnchorsFollowPreparedGraceTiming() throws {
    var expressivity = MusicXMLExpressivityOptions()
    expressivity.graceEnabled = true
    let score = MusicXMLScore(ticksPerQuarter: ScoreTimebase.ticksPerQuarter, notes: [
        makeNote(
            tick: 480,
            duration: 0,
            pitch: .init(step: "D", octave: 4, alter: 0),
            isGrace: true,
            graceStealTimeFollowing: 0.25
        ),
        makeNote(tick: 480, duration: 480, pitch: .init(step: "C", octave: 4, alter: 0)),
    ])
    let plan = makeTestScorePerformancePlan(from: score, expressivity: expressivity)

    let schedule = notationSchedule(plan: plan)
    for event in plan.noteEvents {
        #expect(schedule.notationAnchors.contains { $0.tick == event.performedOnTick })
        #expect(schedule.notationAnchors.contains { $0.tick == event.performedOffTick })
        let attack = try #require(schedule.orderedScheduledEvents.first {
            $0.event.sourceEventID == event.id.description && $0.event.kind == .noteOn(midi: event.midiNote, velocity: event.velocity)
        })
        #expect(attack.event.tick == event.performedOnTick)
    }
}

@Test
func notationAnchorsIncludeArpeggiatedAttacks() {
    var expressivity = MusicXMLExpressivityOptions()
    expressivity.arpeggiateEnabled = true
    let arpeggiate = MusicXMLArpeggiate(attributes: [:])
    let score = MusicXMLScore(ticksPerQuarter: ScoreTimebase.ticksPerQuarter, notes: [
        makeNote(tick: 0, duration: 480, pitch: .init(step: "C", octave: 4, alter: 0), arpeggiate: arpeggiate),
        makeNote(tick: 0, duration: 480, pitch: .init(step: "E", octave: 4, alter: 0), isChord: true, arpeggiate: arpeggiate),
    ])
    let plan = makeTestScorePerformancePlan(from: score, expressivity: expressivity)

    let schedule = notationSchedule(plan: plan)
    let triggerTicks = Set(plan.noteEvents.map(\.performedOnTick))
    #expect(triggerTicks.count == 2)
    #expect(triggerTicks.isSubset(of: Set(schedule.notationAnchors.map(\.tick))))
}

private func notationSchedule(plan: ScorePerformancePlan) -> ScorePerformanceTimeSchedule {
    let tempo = ScoreTempoMap(performanceEvents: plan.tempoEvents)
    let timeline = ScorePerformanceTimeline.build(plan: plan, tempoMap: tempo, handSelection: .both)
    return ScorePerformanceTimeSchedule(timeline: timeline, tickToSeconds: tempo.timeSeconds(atTick:), startTick: 0)
}

private func makeNote(
    tick: Int,
    duration: Int,
    pitch: MusicXMLPitch,
    isChord: Bool = false,
    ties: [MusicXMLTie] = [],
    staff: Int = 1,
    voice: Int = 1,
    isGrace: Bool = false,
    graceSlash: Bool = false,
    graceStealTimePrevious: Double? = nil,
    graceStealTimeFollowing: Double? = nil,
    attackTicks: Int? = nil,
    releaseTicks: Int? = nil,
    articulations: Set<MusicXMLArticulation> = [],
    arpeggiate: MusicXMLArpeggiate? = nil
) -> MusicXMLNoteEvent {
    MusicXMLNoteEvent(
        sourceID: MusicXMLNoteID(
            partID: "P1",
            sourceMeasureIndex: 0,
            sourceMeasureNumberToken: "1",
            staff: staff,
            voice: voice,
            sourceOrdinal: tick * 1_000_000 + MusicXMLPianoValues.midiNote(pitch)! * 1000 + staff * 100 + voice
        ),
        partID: "P1",
        measureNumber: 1,
        tick: tick,
        durationTicks: duration,
        writtenPitch: pitch,
        performance: .init(
            attack: attackTicks.map { .init(quantity: .init(units: Double($0), divisions: .init(unitsPerQuarter: ScoreTimebase.ticksPerQuarter)), ticks: $0) },
            release: releaseTicks.map { .init(quantity: .init(units: Double($0), divisions: .init(unitsPerQuarter: ScoreTimebase.ticksPerQuarter)), ticks: $0) },
            grace: isGrace ? .init(
                slash: graceSlash,
                stealTimePrevious: graceStealTimePrevious.map { .init(value: $0) },
                stealTimeFollowing: graceStealTimeFollowing.map { .init(value: $0) }
            ) : nil
        ),
        isRest: false,
        isChord: isChord,
        isGrace: isGrace,
        ties: ties,
        staff: staff,
        voice: voice,
        articulations: articulations,
        arpeggiates: arpeggiate.map { [$0] } ?? []
    )
}

private func makeTie(_ typeToken: String) -> MusicXMLTie {
    MusicXMLTie(
        sourceID: nil,
        sourceElement: .notation,
        attributes: ["type": typeToken]
    )
}

private func makeRest(tick: Int, duration: Int) -> MusicXMLNoteEvent {
    MusicXMLNoteEvent(
        partID: "P1",
        measureNumber: 1,
        tick: tick,
        durationTicks: duration,
        isRest: true,
        isChord: false,
        staff: 1,
        voice: 1
    )
}
