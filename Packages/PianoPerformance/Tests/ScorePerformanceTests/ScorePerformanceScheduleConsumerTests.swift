import Foundation
import MusicCore
import ScorePerformance
import Testing

struct ScorePerformanceScheduleConsumerTests {
    @Test(arguments: [ScorePerformanceHandSelection.both, .left, .right])
    func publicScheduleKeepsLogicalAnchorsAcrossAudibleHands(_ hand: ScorePerformanceHandSelection) {
        let plan = consumerPlan()
        let tempo = ScoreTempoMap(performanceEvents: plan.tempoEvents)
        let timeline = ScorePerformanceTimeline.build(plan: plan, tempoMap: tempo, handSelection: hand)
        let schedule = ScorePerformanceTimeSchedule(timeline: timeline,
            tickToSeconds: tempo.timeSeconds(atTick:), startTick: 0, leadInSeconds: 0.25)
        let contacts = PianoKeyContactTimeline(plan: plan, timeline: timeline, schedule: schedule)

        // Includes the other hand, unknown hand and a zero-length note's +1
        // boundary; the outside-piano note contributes neither score anchor.
        #expect(timeline.notationAnchorTicks == [0, 480, 481, 960, 1440])
        #expect(schedule.notationAnchors.map(\.tick) == [0, 480, 481, 960, 1440])
        #expect(schedule.notationAnchors[0].timeSeconds == 0.25)
        #expect(schedule.notationAnchors[1].timeSeconds == 1.0625)
        #expect(schedule.timeSeconds(atTick: 481) == schedule.notationAnchors[2].timeSeconds)
        #expect(schedule.channelEvents(tickToSeconds: tempo.timeSeconds(atTick:)).contains {
            if case .noteOn = $0.kind { return true }
            return false
        })
        #expect(!contacts.contacts.isEmpty)
        #expect(timeline.physicalKeyPlanIssues.isEmpty)
    }

    @Test func publicRangeKeepsBoundaryPauseAndExcludesUpperAnchor() {
        let plan = consumerPlan()
        let tempo = ScoreTempoMap(performanceEvents: plan.tempoEvents)
        let timeline = ScorePerformanceTimeline.build(plan: plan, tempoMap: tempo,
            handSelection: .left, activeRange: .init(tickRange: 480..<960), transportStartTick: 480)
        let schedule = ScorePerformanceTimeSchedule(timeline: timeline,
            tickToSeconds: tempo.timeSeconds(atTick:), startTick: 480, leadInSeconds: -0.5)

        #expect(schedule.notationAnchors.map(\.tick) == [480, 481])
        #expect(schedule.notationAnchors[0].timeSeconds == 0.25)
        #expect(schedule.timeSeconds(atTick: 960) == 0.5625)
        #expect(timeline.events.contains { $0.tick == 960 && $0.kind == .pauseSeconds(0.25) })
        #expect(schedule.channelEvents(tickToSeconds: tempo.timeSeconds(atTick:), endTick: 960).contains {
            $0.kind == .noteOff(midi: 60) && $0.timeSeconds == 0.5625
        })
    }

    @Test(arguments: [ScorePerformanceHandSelection.both, .left, .right])
    func publicRangeDoesNotScheduleRetiredOutsideRangeOnsets(_ hand: ScorePerformanceHandSelection) {
        let plan = consumerPlan()
        let tempo = ScoreTempoMap(performanceEvents: plan.tempoEvents)
        let timeline = ScorePerformanceTimeline.build(plan: plan, tempoMap: tempo,
            handSelection: hand, activeRange: .init(tickRange: 480..<800))
        let schedule = ScorePerformanceTimeSchedule(timeline: timeline,
            tickToSeconds: tempo.timeSeconds(atTick:), startTick: 0, leadInSeconds: 0.25)

        #expect(schedule.notationAnchors.map(\.tick) == [480, 481])
        // Logical onsets outside the range are not scheduled transport events.
        #expect(schedule.timeSeconds(atTick: 0) == nil)
        #expect(schedule.timeSeconds(atTick: 960) == nil)
        // The same ticks still have their exact arbitrary-boundary times.
        #expect(schedule.timeSeconds(atTick: 0, tickToSeconds: tempo.timeSeconds(atTick:)) == 0.25)
        #expect(schedule.timeSeconds(atTick: 960, tickToSeconds: tempo.timeSeconds(atTick:)) == 1.125)
        #expect(schedule.timeSeconds(atTick: 480) == 1.0625)
    }

    @Test func pianoAuditionSeekDoesNotRecreateAUnisonOverTheNextAttack() {
        let notes = [
            consumerNote(0, midi: 60, on: 0, off: 240, hand: .left),
            consumerNote(1, midi: 60, on: 0, off: 360, hand: .right),
            consumerNote(2, midi: 60, on: 480, off: 720, hand: .right),
        ]
        let plan = ScorePerformancePlan(id: .init(rawValue: "consumer|" + ScorePerformancePlan.r1PianoAuditionID),
            sourceScoreIdentity: consumerPlan().sourceScoreIdentity,
            order: .init(requested: .performed, applied: .performed),
            resolution: .init(ticksPerQuarter: 480), noteEvents: notes, tempoEvents: [],
            controllerEvents: [(120, UInt8(127)), (960, UInt8(0))].map { tick, value in
                .init(sourceDirectionID: nil, performedOccurrenceIndex: 0, tick: tick,
                      controllerNumber: 64, value: value, outputCapabilityRequirement: .continuousControlChange)
            }, annotations: [], approximations: [])
        let tempo = ScoreTempoMap(performanceEvents: plan.tempoEvents)
        for start in [479, 480, 481] {
            let timeline = ScorePerformanceTimeline.build(plan: plan, tempoMap: tempo,
                                                           handSelection: .both, transportStartTick: start)
            let attack = timeline.events.filter {
                $0.tick == max(480, start) && ($0.kind == .noteOn(midi: 60, velocity: 96) || $0.kind == .noteOff(midi: 60))
            }
            let expected: [ScorePerformanceTimeline.EventKind] = start == 479
                ? [.noteOff(midi: 60), .noteOn(midi: 60, velocity: 96)]
                : [.noteOn(midi: 60, velocity: 96)]
            #expect(attack.map(\.kind) == expected)
            #expect(attack.last?.sourceEventID == notes[2].id.description)
        }
    }

    @Test func publicInvalidPhysicalPlanHasNoEventsContactsOrAnchors() {
        let plan = consumerPlan(id: "public-consumer|" + ScorePhysicalKeyPlan.r1PhysicalOwnershipID)
        let tempo = ScoreTempoMap(performanceEvents: plan.tempoEvents)
        let timeline = ScorePerformanceTimeline.build(plan: plan, tempoMap: tempo, handSelection: .both)
        let schedule = ScorePerformanceTimeSchedule(timeline: timeline,
            tickToSeconds: tempo.timeSeconds(atTick:), startTick: 0)
        let contacts = PianoKeyContactTimeline(plan: plan, timeline: timeline, schedule: schedule)

        #expect(plan.physicalKeyValidationIssues.map(\.reason) == ["physical-key-plan-missing"])
        #expect(timeline.physicalKeyPlanIssues == plan.physicalKeyValidationIssues)
        #expect(timeline.events.isEmpty)
        #expect(timeline.notationAnchorTicks.isEmpty)
        #expect(schedule.orderedScheduledEvents.isEmpty)
        #expect(schedule.notationAnchors.isEmpty)
        #expect(contacts.contacts.isEmpty)
        #expect(schedule.channelEvents(tickToSeconds: tempo.timeSeconds(atTick:)).isEmpty)
    }
}

private func consumerPlan(id: String = "public-consumer") -> ScorePerformancePlan {
    let notes = [
        consumerNote(0, midi: 60, on: 0, off: 960, hand: .left),
        consumerNote(1, midi: 64, on: 480, off: 480, hand: .right),
        consumerNote(2, midi: 20, on: 100, off: 300, hand: .unknown),
        consumerNote(3, midi: 108, on: 960, off: 1440, hand: .unknown),
    ]
    return ScorePerformancePlan(id: .init(rawValue: id),
        sourceScoreIdentity: .init(songID: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
                                  scoreRevision: "public-consumer", logicalInstrumentID: "piano"),
        order: .init(requested: .written, applied: .written),
        resolution: .init(ticksPerQuarter: 480), noteEvents: notes,
        tempoEvents: [.init(sourceDirectionID: nil, performedOccurrenceIndex: 0, tick: 0,
                            quarterBPM: 120, endTick: nil, endQuarterBPM: nil)],
        controllerEvents: [],
        annotations: [(480, 1920), (480, 3840), (960, 1920)].map { tick, duration in
            .init(sourceDirectionID: nil, performedOccurrenceIndex: 0, tick: tick,
                  durationTicks: duration, kind: .pause, text: nil, provenance: [])
        }, approximations: [])
}

private func consumerNote(_ ordinal: Int, midi: Int, on: Int, off: Int, hand: ScoreHand) -> ScorePerformanceNoteEvent {
    let source = ScoreSourceNoteID(partID: "P1", sourceMeasureIndex: 0, sourceMeasureNumberToken: "1",
                                  staff: hand == .left ? 2 : 1, voice: 1, sourceOrdinal: ordinal)
    let occurrence = ScoreNoteOccurrenceID(sourceID: source, occurrenceIndex: 0)
    return ScorePerformanceNoteEvent(id: .init(performedNoteID: occurrence, generatedOrdinal: nil),
        sourceNoteID: source, performedNoteID: occurrence, contributingSourceNoteIDs: [source],
        contributingPerformedNoteIDs: [occurrence], purpose: .source,
        writtenOnTick: on, writtenOffTick: off, performedOnTick: on, performedOffTick: off,
        writtenPitch: nil, midiNote: midi,
        velocityResolution: .init(baseVelocity: 96, curveVelocity: nil, articulationDelta: 0,
                                  unclampedVelocity: 96, velocity: 96, usesGenericDynamicBaseline: false),
        staff: hand == .left ? 2 : 1, voice: 1,
        handAssignment: .init(hand: hand, provenance: .score), fingerings: [], timingProvenance: [])
}
