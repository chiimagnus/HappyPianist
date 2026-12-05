import Diagnostics
import Foundation
@testable import MusicXML
@testable import Practice
import Testing

private let preparationFixture = """
<?xml version="1.0" encoding="UTF-8"?>
<score-partwise version="4.0">
  <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
  <part id="P1"><measure number="1"><attributes><divisions>1</divisions></attributes><note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note><barline location="right"><repeat direction="backward"/></barline></measure></part>
</score-partwise>
"""

@Test
func preparationKeepsSongIdentityAndChangesRevisionWithScoreBytes() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    let url = directory.appending(path: "score.musicxml")
    try Data(preparationFixture.utf8).write(to: url)
    let songID = UUID()
    let file = ImportedMusicXMLFile(fileName: "Fixture", storedURL: url, importedAt: .now)
    let service = PracticePreparationService(diagnosticsReporter: PreparationDiagnosticsReporter())

    let first = try await service.prepare(songID: songID, from: url, file: file, options: .practice)
    let second = try await service.prepare(songID: songID, from: url, file: file, options: .practice)

    #expect(first.identity.songID == songID)
    #expect(first.identity.scoreRevision == second.identity.scoreRevision)
    #expect(first.steps.isEmpty == false)
    #expect(first.measureSpans.isEmpty == false)

    try Data(preparationFixture.replacing("<step>C</step>", with: "<step>D</step>").utf8).write(to: url)
    let replaced = try await service.prepare(songID: songID, from: url, file: file, options: .practice)
    #expect(replaced.identity.scoreRevision != first.identity.scoreRevision)
}

@Test
func preparationKeepsAllFourteenStandardWrittenRhythms() async throws {
    let url = try writePreparationFixture(named: "fourteen-rhythms", contents: fourteenRhythmFixture)
    defer { try? FileManager.default.removeItem(at: url) }

    let prepared = try await PracticePreparationService(
        diagnosticsReporter: PreparationDiagnosticsReporter()
    ).prepare(
        songID: UUID(),
        from: url,
        file: ImportedMusicXMLFile(fileName: "Fourteen Rhythms", storedURL: url, importedAt: .now),
        options: .practice
    )

    #expect(prepared.scoreContext.sourceScore.notes.compactMap { $0.writtenRhythm?.noteType } == MusicXMLNoteType.allCases)
    #expect(prepared.scoreContext.sourceScore.notes.first?.durationTicks == 15)
    #expect(prepared.steps.count == MusicXMLNoteType.allCases.count)
}

@Test
func preparationMapsInvalidWrittenRhythmToTypedFailure() async throws {
    let invalidFixture = preparationFixture.replacing("<type>quarter</type>", with: "")
    let url = try writePreparationFixture(named: "missing-rhythm", contents: invalidFixture)
    defer { try? FileManager.default.removeItem(at: url) }

    await #expect(throws: PracticePreparationError.invalidWrittenRhythm(.missingType)) {
        _ = try await PracticePreparationService(
            diagnosticsReporter: PreparationDiagnosticsReporter()
        ).prepare(
            songID: UUID(),
            from: url,
            file: ImportedMusicXMLFile(fileName: "Missing Rhythm", storedURL: url, importedAt: .now),
            options: .practice
        )
    }
}

@Test
func cancelledPreparationDoesNotProducePreparedPractice() async throws {
    let url = try writePreparationFixture(named: "cancelled")
    defer { try? FileManager.default.removeItem(at: url) }

    let task = Task {
        try await PracticePreparationService(diagnosticsReporter: PreparationDiagnosticsReporter()).prepare(
            songID: UUID(),
            from: url,
            file: ImportedMusicXMLFile(fileName: "Cancelled", storedURL: url, importedAt: .now),
            options: .practice
        )
    }
    task.cancel()

    await #expect(throws: CancellationError.self) {
        _ = try await task.value
    }
}

@Test
func preparationRejectsEmptyStepProjection() async throws {
    let url = try writePreparationFixture(named: "empty-steps")
    defer { try? FileManager.default.removeItem(at: url) }

    let service = PracticePreparationService(
        diagnosticsReporter: PreparationDiagnosticsReporter(),
        stepBuilder: EmptyStepBuilder()
    )

    await #expect(throws: PracticePreparationError.noPlayableNotes) {
        _ = try await service.prepare(
            songID: UUID(),
            from: url,
            file: ImportedMusicXMLFile(fileName: "Empty Steps", storedURL: url, importedAt: .now),
            options: .practice
        )
    }
}

@Test
func preparationRejectsMissingMeasureStructure() async throws {
    let url = try writePreparationFixture(named: "missing-measures")
    defer { try? FileManager.default.removeItem(at: url) }

    let service = PracticePreparationService(
        diagnosticsReporter: PreparationDiagnosticsReporter(),
        parser: MissingMeasureParser()
    )

    await #expect(throws: PracticePreparationError.missingMeasureStructure) {
        _ = try await service.prepare(
            songID: UUID(),
            from: url,
            file: ImportedMusicXMLFile(fileName: "Missing Measures", storedURL: url, importedAt: .now),
            options: .practice
        )
    }
}


@Test(arguments: [30, 60, 100, 240], [false, true])
func r1RearticulationChangesOnlyTheUniquePerformedRelease(tempoBPM: Int, slurred: Bool) async throws {
    let markers = slurred ? ["start", "", "stop", ""] : Array(repeating: "", count: 4)
    let notes = markers.map { marker in
        r1Note(notations: marker.isEmpty ? "" : "<slur type=\"\(marker)\" number=\"1\"/>")
    }.joined()
    let fixture = r1Fixture(notes: notes, tempoBPM: tempoBPM)
    let (baseline, recital, replay) = try await prepareR1Pair(fixture)
    let original = baseline.performancePlan.noteEvents, events = recital.performancePlan.noteEvents
    #expect(events.count == 4)
    #expect(recital.performancePlan == replay.performancePlan)
    #expect(recital.identity == baseline.identity)
    #expect(recital.performancePlan.id != baseline.performancePlan.id)
    #expect(recital.performancePlan.id.rawValue.hasSuffix(MusicXMLInterpretationProfile.r1PianoReference.id))
    #expect(recital.performancePlan.tempoEvents == baseline.performancePlan.tempoEvents)
    #expect(recital.performancePlan.controllerEvents == baseline.performancePlan.controllerEvents)
    #expect(recital.scoreContext.sourceScore.notes.flatMap(\.slurs).map(\.typeToken) == (slurred ? ["start", "stop"] : []))
    #expect(recital.scoreContext.sourceScore.notes.map(\.slurs) == baseline.scoreContext.sourceScore.notes.map(\.slurs))
    #expect(recital.scoreContext.sourceScore.notes.map(\.durationTicks) == baseline.scoreContext.sourceScore.notes.map(\.durationTicks))
    #expect(recital.scoreContext.sourceScore.notes.map(\.writtenRhythm) == baseline.scoreContext.sourceScore.notes.map(\.writtenRhythm))
    for (index, pair) in zip(original, events).enumerated() {
        let (before, after) = pair
        #expect(after.id == before.id)
        #expect(after.sourceNoteID == before.sourceNoteID)
        #expect(after.performedOnTick == before.performedOnTick)
        #expect(after.writtenOnTick == before.writtenOnTick)
        #expect(after.writtenOffTick == before.writtenOffTick)
        #expect(after.velocityResolution == before.velocityResolution)
        #expect(after.staff == before.staff && after.voice == before.voice)
        let expectedProvenance = before.timingProvenance.map { provenance in
            guard provenance.kind == .performanceNotation,
                  provenance.detail == "slur:\(MusicXMLInterpretationProfile.generic.id)" else { return provenance }
            return ScorePerformanceProvenance(kind: .performanceNotation, sourceIdentity: provenance.sourceIdentity,
                detail: "slur:\(MusicXMLInterpretationProfile.r1PianoReference.id)")
        }
        #expect(after.timingProvenance.starts(with: expectedProvenance))
        if index < events.count - 1 {
            #expect(after.performedOffTick > after.performedOnTick)
            #expect(after.performedOffTick < before.performedOffTick)
            #expect(after.timingProvenance.contains {
                $0.kind == .interpretationProfile
                    && $0.detail?.contains("originalOffTick=\(before.performedOffTick)") == true
                    && $0.detail?.contains(MusicXMLInterpretationProfile.r1PianoReference.id) == true
            })
        } else {
            #expect(after == before)
        }
    }

    let tempo = MusicXMLTempoMap(performanceEvents: recital.performancePlan.tempoEvents)
    let timeline = AutoplayPerformanceTimeline.build(plan: recital.performancePlan,
        guideProjection: recital.highlightGuides, stepProjection: recital.steps, tempoMap: tempo, practiceHandMode: .both)
    let schedule = AutoplayTimelineTimeSchedule(timeline: timeline, tickToSeconds: { tempo.timeSeconds(atTick: $0) }, startTick: 0)
    let contacts = PianoKeyContactTimeline(plan: recital.performancePlan, timeline: timeline, schedule: schedule,
        guideProjection: recital.highlightGuides, stepProjection: recital.steps)
    #expect(contacts.contacts.count == events.count)
    for event in events {
        let contact = try #require(contacts.contact(forOccurrenceID: event.id.description))
        let noteOff = try #require(timeline.events.first {
            if case .noteOff = $0.kind { return $0.sourceEventID == event.id.description }
            return false
        })
        #expect(noteOff.tick == event.performedOffTick)
        #expect(contact.releaseSeconds == schedule.timeSeconds(forEventID: noteOff.id))
        #expect(contact.releaseSeconds == tempo.timeSeconds(atTick: event.performedOffTick))
    }
    let interval = 60.0 / Double(tempoBPM) / 8
    let first = try #require(contacts.contacts.first)
    let expectedGap = min(0.080, interval / 2)
    #expect(abs((interval - first.releaseSeconds!) - expectedGap) <= 60.0 / Double(tempoBPM) / Double(MusicXMLTempoMap.ticksPerQuarter) + 1e-8)
}

private let r1ProtectedSourceTimingFixtures: [String] = [
    r1Note(notations: "<articulations><tenuto/></articulations>") + r1Note(),
    r1Note(attributes: " release=\"0\"") + r1Note(),
    r1Note(notations: "<slur type=\"start\" number=\"1\"/>")
        + r1Note().replacing("<step>C</step>", with: "<step>D</step>")
        + r1Note(notations: "<slur type=\"stop\" number=\"1\"/>").replacing("<step>C</step>", with: "<step>E</step>"),
    r1Note(notations: "<slur type=\"start\" number=\"1\"/><articulations><tenuto/></articulations>")
        + r1Note(notations: "<slur type=\"stop\" number=\"1\"/>"),
    r1Note(notations: "<fermata/>") + r1Note(),
    r1Note(notations: "<articulations><staccato/></articulations>") + r1Note()
]

@Test(arguments: r1ProtectedSourceTimingFixtures)
func r1RearticulationPreservesExplicitSourceTiming(notes: String) async throws {
    let (baseline, recital, _) = try await prepareR1Pair(r1Fixture(notes: notes))
    #expect(recital.performancePlan.noteEvents.map(\.performedOffTick) == baseline.performancePlan.noteEvents.map(\.performedOffTick))
    if notes.contains("release=\"0\"") {
        #expect(baseline.scoreContext.sourceScore.notes.first?.releaseTicks == 0)
        #expect(recital.scoreContext.sourceScore.notes.first?.releaseTicks == 0)
    }
    #expect(!recital.performancePlan.noteEvents.contains { event in
        event.timingProvenance.contains { $0.detail?.hasPrefix("piano-rearticulation:") == true }
    })
}

@Test
func r1RearticulationRunsAfterTiesAndNeverCutsConcurrentUnisonOrAnExistingGap() async throws {
    let cases = [
        r1Note(notations: "<slur type=\"start\" number=\"1\"/>") + r1Note(chord: true)
            + r1Note(notations: "<slur type=\"stop\" number=\"1\"/>"),
        r1Note().replacing("<duration>1</duration>", with: "<duration>4</duration>")
            .replacing("<type>32nd</type>", with: "<type>eighth</type>").replacing("<voice>1</voice>", with: "<voice>2</voice>")
            + "<backup><duration>3</duration></backup>"
            + r1Note(notations: "<slur type=\"start\" number=\"1\"/>") + r1Note(notations: "<slur type=\"stop\" number=\"1\"/>"),
        r1Note() + "<note><rest/><duration>1</duration><type>32nd</type></note>" + r1Note(),
        r1Note() + r1Note(chord: true) + r1Note(),
        r1Note().replacingOccurrences(of: "<duration>1</duration>", with: "<duration>4</duration>")
            .replacingOccurrences(of: "<type>32nd</type>", with: "<type>eighth</type>")
            + "<backup><duration>4</duration></backup>" + r1Note() + r1Note() + r1Note()
    ]
    for notes in cases {
        let (baseline, recital, _) = try await prepareR1Pair(r1Fixture(notes: notes))
        #expect(recital.performancePlan.noteEvents.map(\.performedOffTick) == baseline.performancePlan.noteEvents.map(\.performedOffTick))
        #expect(recital.performancePlan.noteEvents.map(\.contributingPerformedNoteIDs) == baseline.performancePlan.noteEvents.map(\.contributingPerformedNoteIDs))
    }
}

@Test
func r1RearticulationUsesTheCanonicalTempoMapAndKeepsPedalEvents() async throws {
    let notes = "<direction><sound damper-pedal=\"yes\"/></direction>" + r1Note(tie: "start")
        + "<direction><sound tempo=\"200\"/></direction>" + r1Note(tie: "stop") + r1Note() + r1Note()
        + "<direction><sound damper-pedal=\"no\"/></direction>"
    let (baseline, recital, replay) = try await prepareR1Pair(r1Fixture(notes: notes))
    #expect(recital.performancePlan == replay.performancePlan)
    #expect(recital.performancePlan.tempoEvents == baseline.performancePlan.tempoEvents)
    #expect(recital.performancePlan.controllerEvents == baseline.performancePlan.controllerEvents)
    #expect(recital.performancePlan.controllerEvents.count == 2)
    let tempo = MusicXMLTempoMap(performanceEvents: recital.performancePlan.tempoEvents)
    let events = recital.performancePlan.noteEvents
    for (event, next) in zip(events, events.dropFirst()) {
        let onset = tempo.timeSeconds(atTick: event.performedOnTick)
        let nextOnset = tempo.timeSeconds(atTick: next.performedOnTick)
        let release = tempo.timeSeconds(atTick: event.performedOffTick)
        let expectedGap = min(0.080, (nextOnset - onset) / 2)
        let tickSeconds = tempo.timeSeconds(atTick: event.performedOffTick + 1) - release
        #expect(nextOnset - release >= expectedGap - 1e-8)
        #expect(nextOnset - release <= expectedGap + tickSeconds + 1e-8)
    }
}

@Test
func r1RearticulationKeepsDefaultPreparationAndRepeatedOccurrenceIdentities() async throws {
    let (baseline, recital, _) = try await prepareR1Pair(preparationFixture)
    #expect(PracticePreparationOptions.practice.interpretationProfile == .generic)
    #expect(PracticePreparationOptions.referencePlayback.interpretationProfile == .generic)
    #expect(baseline.performancePlan.noteEvents.count == 2)
    #expect(recital.performancePlan.noteEvents.map(\.id) == baseline.performancePlan.noteEvents.map(\.id))
    #expect(recital.performancePlan.noteEvents[0].performedOffTick < baseline.performancePlan.noteEvents[0].performedOffTick)
    #expect(recital.performancePlan.noteEvents[1].performedOffTick == baseline.performancePlan.noteEvents[1].performedOffTick)
}

@Test(arguments: [-0.25, 0.0, 0.25, 1.25], [false, true])
func explicitReleaseSurvivesSlurInPlanPlaybackAndContacts(releaseOffset: Double, repeated: Bool) async throws {
    let notes = r1Note(attributes: " release=\"\(releaseOffset)\"", notations: "<slur type=\"start\" number=\"1\"/>")
        + "<note><rest/><duration>1</duration><voice>1</voice><type>32nd</type><staff>1</staff></note>"
        + r1Note(notations: "<slur type=\"stop\" number=\"1\"/>").replacing("<step>C</step>", with: "<step>D</step>")
        + (repeated ? "<barline location=\"right\"><repeat direction=\"backward\"/></barline>" : "")
    let (baseline, recital, replay) = try await prepareR1Pair(r1Fixture(notes: notes))
    let divisionTicks = MusicXMLTempoMap.ticksPerQuarter / 8
    let offsetTicks = Int(releaseOffset * Double(divisionTicks))
    let sourceNotes = baseline.scoreContext.sourceScore.notes
    #expect(sourceNotes.first?.releaseTicks == offsetTicks)
    #expect(sourceNotes.map(\.durationTicks) == [divisionTicks, divisionTicks, divisionTicks])
    #expect(sourceNotes.flatMap(\.slurs).map(\.typeToken) == ["start", "stop"])
    #expect(recital.scoreContext.sourceScore.notes == sourceNotes)
    #expect(recital.performancePlan == replay.performancePlan)
    #expect(recital.performancePlan.noteEvents.map(\.id) == baseline.performancePlan.noteEvents.map(\.id))
    for prepared in [baseline, recital] {
        let events = prepared.performancePlan.noteEvents.filter { $0.midiNote == 60 }
        #expect(events.count == (repeated ? 2 : 1))
        #expect(Set(events.map(\.id)).count == events.count)
        for event in events {
            #expect(event.performedOffTick == event.writtenOffTick + offsetTicks)
            #expect(event.timingProvenance.contains { $0.kind == .performanceOffset })
            #expect(event.timingProvenance.contains {
                $0.kind == .performanceNotation && $0.detail?.hasPrefix("slur:") == true
            })
        }
        try expectPlanReleasesReachPlaybackAndContacts(prepared)
    }
}

@Test(arguments: ["", " attack=\"0.25\"", " release=\"-0.25\"", " release=\"0\"", " release=\"0.25\""])
func slurKeepsDefaultReleaseWhenExplicitPerformanceTimingIsDisabled(attributes: String) async throws {
    let notes = r1Note(attributes: attributes, notations: "<slur type=\"start\" number=\"1\"/>")
        + "<note><rest/><duration>1</duration><voice>1</voice><type>32nd</type><staff>1</staff></note>"
        + r1Note(notations: "<slur type=\"stop\" number=\"1\"/>").replacing("<step>C</step>", with: "<step>D</step>")
    let (baseline, recital, _) = try await prepareR1Pair(r1Fixture(notes: notes))
    let sourceNotes = baseline.scoreContext.sourceScore.notes
    let disabled = ScoreTimingScheduleBuilder().build(notes: sourceNotes, performanceTimingEnabled: false)
    #expect(disabled[0].performedOffTick == disabled[2].performedOnTick)
    #expect(disabled[0].releasePolicy == .slurLegato)
    #expect(!disabled[0].provenance.contains(.performanceOffset))
    if !attributes.contains("release") {
        for prepared in [baseline, recital] {
            let first = try #require(prepared.performancePlan.noteEvents.first)
            let last = try #require(prepared.performancePlan.noteEvents.last)
            #expect(first.performedOffTick == last.performedOnTick)
            #expect(first.performedOnTick == (attributes.isEmpty ? 0 : MusicXMLTempoMap.ticksPerQuarter / 32))
            try expectPlanReleasesReachPlaybackAndContacts(prepared)
        }
    }
}

@Test(arguments: [-0.25, 0.0, 0.25])
func explicitTieEndReleaseKeepsOneSoundAndContactInsideSlur(releaseOffset: Double) async throws {
    let notes = r1Note(notations: "<slur type=\"start\" number=\"1\"/>", tie: "start")
        + r1Note(attributes: " release=\"\(releaseOffset)\"", tie: "stop")
        + "<note><rest/><duration>1</duration><voice>1</voice><type>32nd</type><staff>1</staff></note>"
        + r1Note(notations: "<slur type=\"stop\" number=\"1\"/>").replacing("<step>C</step>", with: "<step>D</step>")
    let (baseline, recital, replay) = try await prepareR1Pair(r1Fixture(notes: notes))
    #expect(recital.performancePlan == replay.performancePlan)
    #expect(recital.scoreContext.sourceScore.notes.flatMap(\.slurs).map(\.typeToken) == ["start", "stop"])
    for prepared in [baseline, recital] {
        #expect(prepared.performancePlan.noteEvents.count == 2)
        let tied = try #require(prepared.performancePlan.noteEvents.first)
        #expect(tied.contributingPerformedNoteIDs.count == 2)
        #expect(tied.performedOffTick == tied.writtenOffTick + Int(releaseOffset * Double(MusicXMLTempoMap.ticksPerQuarter / 8)))
        #expect(tied.timingProvenance.contains { $0.kind == .performanceOffset })
        try expectPlanReleasesReachPlaybackAndContacts(prepared)
    }
}

@Test(arguments: [-0.25, 0.0, 0.25], [0, 1, 2])
func r1SlurredRepeatedKeysKeepEveryExplicitRelease(releaseOffset: Double, explicitIndex: Int) async throws {
    let notes = ["start", "", "stop", ""].enumerated().map { index, marker in
        r1Note(
            attributes: index == explicitIndex ? " release=\"\(releaseOffset)\"" : "",
            notations: marker.isEmpty ? "" : "<slur type=\"\(marker)\" number=\"1\"/>"
        )
    }.joined()
    let (baseline, recital, replay) = try await prepareR1Pair(r1Fixture(notes: notes))
    #expect(recital.performancePlan == replay.performancePlan)
    #expect(recital.scoreContext.sourceScore.notes == baseline.scoreContext.sourceScore.notes)
    #expect(recital.performancePlan.noteEvents.map(\.id) == baseline.performancePlan.noteEvents.map(\.id))
    let offsetTicks = Int(releaseOffset * Double(MusicXMLTempoMap.ticksPerQuarter / 8))
    for prepared in [baseline, recital] {
        #expect(prepared.performancePlan.noteEvents.count == 4)
        let explicit = prepared.performancePlan.noteEvents[explicitIndex]
        #expect(explicit.performedOffTick == explicit.writtenOffTick + offsetTicks)
        #expect(explicit.timingProvenance.contains { $0.kind == .performanceOffset })
        #expect(!explicit.timingProvenance.contains { $0.detail?.hasPrefix("piano-rearticulation:") == true })
        if releaseOffset <= 0 {
            try expectPlanReleasesReachPlaybackAndContacts(prepared)
        } else {
            let plan = prepared.performancePlan
            let tempo = MusicXMLTempoMap(performanceEvents: plan.tempoEvents)
            let timeline = AutoplayPerformanceTimeline.build(plan: plan,
                guideProjection: prepared.highlightGuides, stepProjection: prepared.steps, tempoMap: tempo, practiceHandMode: .both)
            let schedule = AutoplayTimelineTimeSchedule(timeline: timeline,
                tickToSeconds: { tempo.timeSeconds(atTick: $0) }, startTick: 0)
            let contacts = PianoKeyContactTimeline(plan: plan, timeline: timeline, schedule: schedule,
                guideProjection: prepared.highlightGuides, stepProjection: prepared.steps)
            let next = plan.noteEvents[explicitIndex + 1]
            let noteOff = try #require(timeline.events.first {
                if case .noteOff = $0.kind { return $0.sourceEventID == explicit.id.description }
                return false
            })
            let contact = try #require(contacts.contact(forOccurrenceID: explicit.id.description))
            // 同键重叠仍由既有 transport 重触发保护处理，不能把提前的 off 当成原生计划 release。
            #expect(timeline.transportMetrics.retriggeredEventCount == 1)
            #expect(timeline.transportMetrics.preventedStaleOffCount == 1)
            #expect(timeline.transportMetrics.orphanOffCount == 0)
            #expect(noteOff.tick == next.performedOnTick)
            #expect(noteOff.tick < explicit.performedOffTick)
            #expect(contact.releaseSeconds == schedule.timeSeconds(forEventID: noteOff.id))
            #expect(contact.releaseSeconds != tempo.timeSeconds(atTick: explicit.performedOffTick))
        }
    }
}

@Test(arguments: [30, 60, 100, 240], [2, 4])
func r1CompletedTieTailKeepsOneAttackAndAllWrittenContributors(tempoBPM: Int, chainLength: Int) async throws {
    var chain = [r1Note(notations: "<slur type=\"start\" number=\"1\"/>", tie: "start")]
    chain += Array(repeating: tieMiddleNote(), count: chainLength - 2)
    chain.append(r1Note(tie: "stop"))
    let following = r1Note(notations: "<slur type=\"stop\" number=\"1\"/>")
        + r1Note(attributes: " release=\"0\"") + tieFixtureRest
        + "<barline location=\"right\"><repeat direction=\"backward\"/></barline>"
    let fixture = preparationMeasuresFixture(chain + [following])
        .replacing("tempo=\"100\"", with: "tempo=\"\(tempoBPM)\"")
    let (baseline, recital, replay) = try await prepareR1Pair(fixture)
    let original = baseline.performancePlan.noteEvents, events = recital.performancePlan.noteEvents
    #expect(events.count == 6)
    #expect(recital.performancePlan == replay.performancePlan)
    #expect(recital.scoreContext.sourceScore.notes == baseline.scoreContext.sourceScore.notes)
    #expect(recital.performancePlan.id.rawValue.hasSuffix("r1-piano-rearticulation-v3"))
    #expect(Set(events.flatMap(\.contributingPerformedNoteIDs)).count == 2 * (chainLength + 2))
    let tempo = MusicXMLTempoMap(performanceEvents: recital.performancePlan.tempoEvents)
    for (index, pair) in zip(original, events).enumerated() {
        let (before, after) = pair
        #expect(after.id == before.id && after.sourceNoteID == before.sourceNoteID)
        #expect(after.performedNoteID == before.performedNoteID)
        #expect(after.contributingSourceNoteIDs == before.contributingSourceNoteIDs)
        #expect(after.contributingPerformedNoteIDs == before.contributingPerformedNoteIDs)
        #expect(after.writtenOnTick == before.writtenOnTick && after.writtenOffTick == before.writtenOffTick)
        #expect(after.performedOnTick == before.performedOnTick)
        #expect(after.velocityResolution == before.velocityResolution)
        #expect(after.handAssignment == before.handAssignment && after.fingerings == before.fingerings)
        #expect(after.staff == before.staff && after.voice == before.voice)
        if index % 3 == 0 {
            #expect(after.contributingSourceNoteIDs.map(\.sourceMeasureIndex) == Array(1...chainLength))
            #expect(after.contributingPerformedNoteIDs.count == chainLength)
        }
        if index % 3 < 2 {
            let next = events[index + 1]
            #expect(before.performedOffTick == next.performedOnTick)
            #expect(after.performedOnTick < after.performedOffTick && after.performedOffTick < next.performedOnTick)
            let nextSeconds = tempo.timeSeconds(atTick: next.performedOnTick)
            let releaseSeconds = tempo.timeSeconds(atTick: after.performedOffTick)
            let expectedGap = min(0.080, (nextSeconds - tempo.timeSeconds(atTick: after.performedOnTick)) / 2)
            let tickSeconds = tempo.timeSeconds(atTick: after.performedOffTick + 1) - releaseSeconds
            #expect(nextSeconds - releaseSeconds >= expectedGap - 1e-8)
            #expect(nextSeconds - releaseSeconds <= expectedGap + tickSeconds + 1e-8)
            #expect(after.timingProvenance.contains {
                $0.kind == .interpretationProfile && $0.sourceIdentity == next.id.description
                    && $0.detail?.contains("originalOffTick=\(before.performedOffTick)") == true
                    && $0.detail?.contains("performedOffTick=\(after.performedOffTick)") == true
            })
        } else {
            #expect(after == before)
        }
    }
    try expectPlanReleasesReachPlaybackAndContacts(recital)
}

@Test(arguments: [-0.25, 0.0, 0.25], [0, 1, 2])
func r1CompletedTieTailPreservesEveryExplicitRelease(releaseOffset: Double, explicitIndex: Int) async throws {
    var chain = [r1Note(tie: "start"), tieMiddleNote(), r1Note(tie: "stop")]
    chain[explicitIndex] = chain[explicitIndex].replacing("<note>", with: "<note release=\"\(releaseOffset)\">")
    let (baseline, recital, _) = try await prepareR1Pair(r1Fixture(notes: chain.joined() + r1Note()))
    let before = try #require(baseline.performancePlan.noteEvents.first)
    let after = try #require(recital.performancePlan.noteEvents.first)
    #expect(after == before)
    #expect(after.contributingPerformedNoteIDs.count == 3)
    #expect(after.timingProvenance.contains { $0.kind == .performanceOffset })
    #expect(!after.timingProvenance.contains { $0.detail?.hasPrefix("piano-rearticulation:") == true })
    // 起/中段 release 保持既有共享解释；候选入口另行拒绝冲突，末端正 offset 的重叠仍由 transport 诊断。
    if explicitIndex != 2 || releaseOffset <= 0 {
        try expectPlanReleasesReachPlaybackAndContacts(recital)
    }
}

@Test(arguments: [0, 1, 2], ["<articulations><tenuto/></articulations>", "<articulations><staccato/></articulations>", "<fermata/>"])
func r1CompletedTieTailProtectsConflictingNotations(index: Int, notation: String) async throws {
    var chain = [r1Note(tie: "start"), tieMiddleNote(), r1Note(tie: "stop")]
    chain[index] = chain[index].replacing("<notations>", with: "<notations>\(notation)")
    let (baseline, recital, _) = try await prepareR1Pair(r1Fixture(notes: chain.joined() + r1Note()))
    #expect(recital.performancePlan.noteEvents.map(\.performedOffTick)
        == baseline.performancePlan.noteEvents.map(\.performedOffTick))
    #expect(recital.performancePlan.noteEvents.map(\.contributingPerformedNoteIDs)
        == baseline.performancePlan.noteEvents.map(\.contributingPerformedNoteIDs))
    #expect(!recital.performancePlan.noteEvents.flatMap(\.timingProvenance).contains {
        $0.detail?.hasPrefix("piano-rearticulation:") == true
    })
}

@Test
func r1CompletedTieTailProtectsIncompleteChainsUnisonEarlierOverlapAndGaps() async throws {
    let complete = r1Note(tie: "start") + r1Note(tie: "stop")
    let otherVoice = r1Note(chord: true).replacing("<voice>1</voice>", with: "<voice>2</voice>")
    let longEarlier = r1Note().replacing("<duration>1</duration>", with: "<duration>8</duration>")
        .replacing("<voice>1</voice>", with: "<voice>2</voice>")
    let cases: [String] = [
        r1Note(tie: "start") + r1Note(),
        r1Note(tie: "stop") + r1Note(),
        tieMiddleNote() + r1Note(),
        r1Note(tie: "start") + tieMiddleNote() + r1Note(),
        tieMiddleNote() + r1Note(tie: "stop") + r1Note(),
        r1Note(tie: "start") + tieFixtureRest + r1Note(tie: "stop") + r1Note(),
        r1Note(tie: "start") + otherVoice + r1Note(tie: "stop") + r1Note(),
        longEarlier + "<backup><duration>7</duration></backup>" + complete + r1Note(),
        complete + tieFixtureRest + r1Note(),
        complete + r1Note(tie: "stop"),
        complete + tieMiddleNote(),
        complete + r1Note().replacing("<step>C</step>", with: "<step>D</step>")
    ]
    for notes in cases {
        let (baseline, recital, _) = try await prepareR1Pair(r1Fixture(notes: notes))
        #expect(recital.performancePlan.noteEvents.map(\.performedOffTick)
            == baseline.performancePlan.noteEvents.map(\.performedOffTick))
        #expect(recital.performancePlan.noteEvents.map(\.contributingPerformedNoteIDs)
            == baseline.performancePlan.noteEvents.map(\.contributingPerformedNoteIDs))
        #expect(!recital.performancePlan.noteEvents.flatMap(\.timingProvenance).contains {
            $0.detail?.hasPrefix("piano-rearticulation:") == true
        })
    }
}

@Test(arguments: [false, true])
func r1NeverShortensACompleteTieAtAnInteriorIndependentAttack(explicitNextRelease: Bool) async throws {
    let chain = r1Note(tie: "start") + tieMiddleNote() + tieMiddleNote() + r1Note(tie: "stop")
    let next = r1Note(attributes: explicitNextRelease ? " release=\"-0.25\"" : "")
        .replacing("<voice>1</voice>", with: "<voice>2</voice>")
        .replacing("<staff>1</staff>", with: "<staff>2</staff>")
    let notes = chain + "<backup><duration>4</duration></backup>" + tieFixtureRest + next
    let (baseline, recital, _) = try await prepareR1Pair(r1Fixture(notes: notes))
    let plan = recital.performancePlan, held = try #require(plan.noteEvents.first)
    #expect(plan.noteEvents == baseline.performancePlan.noteEvents)
    #expect(plan.noteEvents.count == 2 && held.contributingPerformedNoteIDs.count == 4)
    #expect(held.performedOffTick == held.writtenOffTick)
    let tempo = MusicXMLTempoMap(performanceEvents: plan.tempoEvents)
    let timeline = AutoplayPerformanceTimeline.build(plan: plan,
        guideProjection: recital.highlightGuides, stepProjection: recital.steps, tempoMap: tempo, practiceHandMode: .both)
    let noteOff = try #require(timeline.events.first {
        if case .noteOff = $0.kind { return $0.sourceEventID == held.id.description }
        return false
    })
    #expect(timeline.transportMetrics.retriggeredEventCount == 1)
    #expect(timeline.transportMetrics.preventedStaleOffCount == 1)
    #expect(noteOff.tick == plan.noteEvents[1].performedOnTick)
    #expect(noteOff.tick < held.performedOffTick)
    // 此处仍是未解释的计划/transport 分歧，不能作为演奏候选通过。
}

@Test
func r1CompletedTieTailKeepsPositiveDurationAtCanonicalTickResolution() async throws {
    let notes = r1Note(tie: "start") + r1Note(tie: "stop") + r1Note() + r1Note()
    let fixture = r1Fixture(notes: notes)
        .replacing("<divisions>8</divisions>", with: "<divisions>\(MusicXMLTempoMap.ticksPerQuarter)</divisions>")
    let (baseline, recital, _) = try await prepareR1Pair(fixture)
    let original = baseline.performancePlan.noteEvents, events = recital.performancePlan.noteEvents
    #expect(events.count == 3)
    #expect(original[0].performedOffTick == 2 && events[0].performedOffTick == 1)
    #expect(events[0].performedOnTick == 0 && events[0].contributingPerformedNoteIDs.count == 2)
    #expect(events[1] == original[1])
    #expect(recital.performancePlan.approximations.contains {
        $0.eventIdentity == events[1].id.description && $0.reason == "r1-rearticulation-insufficient-tick-resolution"
    })
    try expectPlanReleasesReachPlaybackAndContacts(recital)
}

@Test(arguments: [false, true], ["", "-0.25", "0", "0.25"])
func preparationMergesContinuousCrossMeasureTiesAndKeepsTerminalRelease(repeated: Bool, release: String) async throws {
    let finalAttributes = release.isEmpty ? "" : " release=\"\(release)\""
    let fixture = preparationMeasuresFixture([
        r1Note(tie: "start"),
        tieMiddleNote(),
        r1Note(attributes: finalAttributes, tie: "stop") + tieFixtureRest
            + (repeated ? "<barline location=\"right\"><repeat direction=\"backward\"/></barline>" : "")
    ])
    let (baseline, recital, replay) = try await prepareR1Pair(fixture)
    #expect(recital.performancePlan == replay.performancePlan)
    #expect(recital.scoreContext.sourceScore.notes == baseline.scoreContext.sourceScore.notes)
    let division = MusicXMLTempoMap.ticksPerQuarter / 8
    let offset = Int((Double(release) ?? 0) * Double(division))
    for prepared in [baseline, recital] {
        let events = prepared.performancePlan.noteEvents
        #expect(events.count == (repeated ? 2 : 1))
        #expect(Set(events.flatMap(\.contributingPerformedNoteIDs)).count == (repeated ? 6 : 3))
        for (index, event) in events.enumerated() {
            #expect(event.contributingSourceNoteIDs.map(\.sourceMeasureIndex) == [1, 2, 3])
            #expect(event.contributingPerformedNoteIDs.map(\.occurrenceIndex)
                == (repeated ? [index * 3, index * 3 + 1, index * 3 + 2] : [0, 0, 0]))
            #expect(event.writtenOnTick == index * division * 4)
            #expect(event.writtenOffTick == event.writtenOnTick + division * 3)
            #expect(event.performedOnTick == event.writtenOnTick)
            #expect(event.performedOffTick == event.writtenOffTick + offset)
        }
        try expectPlanReleasesReachPlaybackAndContacts(prepared)
    }
}

@Test(arguments: ["endings", "dal-segno"])
func preparationKeepsTieContributorsSeparateAcrossPerformedRoutes(route: String) async throws {
    let measures: [String]
    let expectedSourceMeasures: [[Int]]
    if route == "endings" {
        measures = [
            "<barline location=\"left\"><repeat direction=\"forward\"/></barline>" + r1Note(tie: "start"),
            "<barline location=\"left\"><ending number=\"1\" type=\"start\"/></barline>" + r1Note(tie: "stop")
                + "<barline location=\"right\"><ending number=\"1\" type=\"stop\"/><repeat direction=\"backward\"/></barline>",
            "<barline location=\"left\"><ending number=\"2\" type=\"start\"/></barline>" + r1Note(tie: "stop")
                + "<barline location=\"right\"><ending number=\"2\" type=\"stop\"/></barline>"
        ]
        expectedSourceMeasures = [[1, 2], [1, 3]]
    } else {
        measures = [
            "<direction><sound segno=\"S1\"/></direction>" + r1Note(tie: "start"),
            r1Note(tie: "stop") + "<direction><sound dalsegno=\"S1\"/></direction>"
        ]
        expectedSourceMeasures = [[1, 2], [1, 2]]
    }
    let (baseline, recital, _) = try await prepareR1Pair(preparationMeasuresFixture(measures))
    for prepared in [baseline, recital] {
        let events = prepared.performancePlan.noteEvents
        #expect(events.count == 2)
        #expect(events.map { $0.contributingSourceNoteIDs.map(\.sourceMeasureIndex) } == expectedSourceMeasures)
        #expect(events.map { $0.contributingPerformedNoteIDs.map(\.occurrenceIndex) } == [[0, 1], [2, 3]])
        #expect(Set(events.flatMap(\.contributingPerformedNoteIDs)).count == 4)
        try expectPlanReleasesReachPlaybackAndContacts(prepared)
    }
}

@Test
func preparationNeverCarriesATieAcrossAGapOrAnIndependentSameKeyAttack() async throws {
    let gapFixture = r1Fixture(notes: r1Note(tie: "start") + tieFixtureRest + r1Note(tie: "stop"))
    let interruptedFixture = r1Fixture(notes:
        r1Note(tie: "start").replacing("<duration>1</duration>", with: "<duration>2</duration>")
            .replacing("<type>32nd</type>", with: "<type>16th</type>")
        + "<backup><duration>1</duration></backup>" + r1Note() + r1Note(tie: "stop"))
    let jumpFixture = preparationMeasuresFixture([
        "<direction><sound segno=\"S1\"/></direction>" + r1Note(tie: "start"),
        r1Note().replacing("<step>C</step>", with: "<step>D</step>") + "<direction><sound dalsegno=\"S1\"/></direction>",
        r1Note(tie: "stop")
    ])
    for (fixture, expectedCount) in [(gapFixture, 2), (interruptedFixture, 3), (jumpFixture, 5)] {
        let (baseline, recital, _) = try await prepareR1Pair(fixture)
        for prepared in [baseline, recital] {
            #expect(prepared.performancePlan.noteEvents.count == expectedCount)
            #expect(prepared.performancePlan.noteEvents.allSatisfy { $0.contributingPerformedNoteIDs.count == 1 })
            if fixture != interruptedFixture {
                try expectPlanReleasesReachPlaybackAndContacts(prepared)
            }
        }
    }
}

@Test
func preparationKeepsConcurrentSamePitchTieVoicesSeparateAcrossRepeats() async throws {
    let secondVoiceStart = r1Note(tie: "start").replacing("<voice>1</voice>", with: "<voice>2</voice>")
    let secondVoiceStop = r1Note(tie: "stop").replacing("<voice>1</voice>", with: "<voice>2</voice>")
    let fixture = preparationMeasuresFixture([
        r1Note(tie: "start") + "<backup><duration>1</duration></backup>" + secondVoiceStart,
        r1Note(tie: "stop") + "<backup><duration>1</duration></backup>" + secondVoiceStop
            + "<barline location=\"right\"><repeat direction=\"backward\"/></barline>"
    ])
    let (baseline, recital, _) = try await prepareR1Pair(fixture)
    for prepared in [baseline, recital] {
        let events = prepared.performancePlan.noteEvents
        #expect(events.count == 4)
        #expect(Set(events.flatMap(\.contributingPerformedNoteIDs)).count == 8)
        for event in events {
            #expect(event.contributingPerformedNoteIDs.count == 2)
            #expect(event.contributingSourceNoteIDs.map(\.sourceMeasureIndex) == [1, 2])
            #expect(event.contributingSourceNoteIDs.allSatisfy { $0.voice == event.voice })
        }
        try expectPlanReleasesReachPlaybackAndContacts(prepared)
    }
}

@Test(arguments: [-0.25, 0.0, 0.25], [0, 1])
func sharedPreparationKeepsItsExistingPolicyForTieStartReleaseConflicts(release: Double, sourceIndex: Int) async throws {
    let attribute = " release=\"\(release)\""
    let notes = r1Note(attributes: sourceIndex == 0 ? attribute : "", tie: "start")
        + tieMiddleNote(attributes: sourceIndex == 1 ? attribute : "")
        + r1Note(tie: "stop")
    let (baseline, recital, _) = try await prepareR1Pair(r1Fixture(notes: notes))
    for prepared in [baseline, recital] {
        let source = prepared.scoreContext.sourceScore.notes[sourceIndex]
        #expect(source.releaseTicks == Int(release * Double(MusicXMLTempoMap.ticksPerQuarter / 8)))
        #expect(source.startsTie)
        #expect(prepared.performancePlan.noteEvents.count == 1)
        let event = try #require(prepared.performancePlan.noteEvents.first)
        #expect(event.contributingPerformedNoteIDs.count == 3)
        #expect(event.performedOffTick == event.writtenOffTick)
        #expect(event.timingProvenance.contains { $0.kind == .performanceOffset })
        // 此为共享准备层的既有冲突政策；R1 source-candidate 必须拒绝，不能据此接受演出候选。
        try expectPlanReleasesReachPlaybackAndContacts(prepared)
    }
}

private let tieFixtureRest = "<note><rest/><duration>1</duration><voice>1</voice><type>32nd</type><staff>1</staff></note>"

private func tieMiddleNote(attributes: String = "") -> String {
    r1Note(attributes: attributes, tie: "stop")
        .replacing("<voice>", with: "<tie type=\"start\"/><voice>")
        .replacing("</notations>", with: "<tied type=\"start\"/></notations>")
}

private func preparationMeasuresFixture(_ contents: [String]) -> String {
    let measures = contents.enumerated().map { index, content in
        let attributes = index == 0
            ? "<attributes><divisions>8</divisions></attributes><direction><sound tempo=\"100\"/></direction>" : ""
        return "<measure number=\"\(index + 1)\">\(attributes)\(content)</measure>"
    }.joined()
    return "<score-partwise version=\"4.0\"><part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list><part id=\"P1\">\(measures)</part></score-partwise>"
}

private func expectPlanReleasesReachPlaybackAndContacts(_ prepared: PreparedPractice) throws {
    let plan = prepared.performancePlan
    let tempo = MusicXMLTempoMap(performanceEvents: plan.tempoEvents)
    let timeline = AutoplayPerformanceTimeline.build(plan: plan,
        guideProjection: prepared.highlightGuides, stepProjection: prepared.steps, tempoMap: tempo, practiceHandMode: .both)
    let schedule = AutoplayTimelineTimeSchedule(timeline: timeline, tickToSeconds: { tempo.timeSeconds(atTick: $0) }, startTick: 0)
    let contacts = PianoKeyContactTimeline(plan: plan, timeline: timeline, schedule: schedule,
        guideProjection: prepared.highlightGuides, stepProjection: prepared.steps)
    #expect(contacts.contacts.count == plan.noteEvents.count)
    #expect(timeline.transportMetrics.retriggeredEventCount == 0)
    #expect(timeline.transportMetrics.preventedStaleOffCount == 0)
    #expect(timeline.transportMetrics.orphanOffCount == 0)
    let noteOns = timeline.events.filter {
        if case .noteOn = $0.kind { return true }
        return false
    }
    #expect(noteOns.count == plan.noteEvents.count)
    let noteOffs = timeline.events.filter {
        if case .noteOff = $0.kind { return true }
        return false
    }
    #expect(noteOffs.count == plan.noteEvents.count)
    for event in plan.noteEvents {
        let contact = try #require(contacts.contact(forOccurrenceID: event.id.description))
        let matchingOns = noteOns.filter { $0.sourceEventID == event.id.description }
        let matchingOffs = noteOffs.filter { $0.sourceEventID == event.id.description }
        #expect(matchingOns.count == 1 && matchingOns.first?.tick == event.performedOnTick)
        #expect(matchingOffs.count == 1)
        let noteOff = try #require(matchingOffs.first)
        #expect(noteOff.tick == event.performedOffTick)
        #expect(contact.releaseSeconds == schedule.timeSeconds(forEventID: noteOff.id))
        #expect(contact.releaseSeconds == tempo.timeSeconds(atTick: event.performedOffTick))
    }
}

private func r1Fixture(notes: String, tempoBPM: Int = 100) -> String {
    """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>8</divisions></attributes>
    <direction><sound tempo="\(tempoBPM)"/></direction>\(notes)
    </measure></part></score-partwise>
    """
}

private func r1Note(attributes: String = "", notations: String = "", tie: String? = nil, chord: Bool = false) -> String {
    let tieElement = tie.map { "<tie type=\"\($0)\"/>" } ?? ""
    let tiedNotation = tie.map { "<tied type=\"\($0)\"/>" } ?? ""
    return "<note\(attributes)>\(chord ? "<chord/>" : "")<pitch><step>C</step><octave>4</octave></pitch><duration>1</duration>\(tieElement)<voice>1</voice><type>32nd</type><staff>1</staff><notations>\(notations)\(tiedNotation)</notations></note>"
}

private func prepareR1Pair(_ fixture: String) async throws -> (PreparedPractice, PreparedPractice, PreparedPractice) {
    let url = try writePreparationFixture(named: "r1-rearticulation", contents: fixture)
    defer { try? FileManager.default.removeItem(at: url) }
    let service = PracticePreparationService(diagnosticsReporter: PreparationDiagnosticsReporter())
    let songID = UUID(), file = ImportedMusicXMLFile(fileName: "R1 synthetic fixture", storedURL: url, importedAt: .now)
    let baseline = try await service.prepare(songID: songID, from: url, file: file, options: .referencePlayback)
    let recital = try await service.prepare(songID: songID, from: url, file: file, options: .r1ReferencePlayback)
    let replay = try await service.prepare(songID: songID, from: url, file: file, options: .r1ReferencePlayback)
    #expect(try String(contentsOf: url, encoding: .utf8) == fixture)
    return (baseline, recital, replay)
}

private func writePreparationFixture(named name: String, contents: String = preparationFixture) throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(name)-\(UUID().uuidString).musicxml")
    try Data(contents.utf8).write(to: url)
    return url
}

private let fourteenRhythmFixture = """
<score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
<part id="P1"><measure number="1"><attributes><divisions>256</divisions></attributes>
<note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>1024th</type></note>
<note><pitch><step>D</step><octave>4</octave></pitch><duration>2</duration><type>512th</type></note>
<note><pitch><step>E</step><octave>4</octave></pitch><duration>4</duration><type>256th</type></note>
<note><pitch><step>F</step><octave>4</octave></pitch><duration>8</duration><type>128th</type></note>
<note><pitch><step>G</step><octave>4</octave></pitch><duration>16</duration><type>64th</type></note>
<note><pitch><step>A</step><octave>4</octave></pitch><duration>32</duration><type>32nd</type></note>
<note><pitch><step>B</step><octave>4</octave></pitch><duration>64</duration><type>16th</type></note>
<note><pitch><step>C</step><octave>5</octave></pitch><duration>128</duration><type>eighth</type></note>
<note><pitch><step>D</step><octave>5</octave></pitch><duration>256</duration><type>quarter</type></note>
<note><pitch><step>E</step><octave>5</octave></pitch><duration>512</duration><type>half</type></note>
<note><pitch><step>F</step><octave>5</octave></pitch><duration>1024</duration><type>whole</type></note>
<note><pitch><step>G</step><octave>5</octave></pitch><duration>2048</duration><type>breve</type></note>
<note><pitch><step>A</step><octave>5</octave></pitch><duration>4096</duration><type>long</type></note>
<note><pitch><step>B</step><octave>5</octave></pitch><duration>8192</duration><type>maxima</type></note>
</measure></part></score-partwise>
"""

private struct EmptyStepBuilder: PracticeStepBuilderProtocol {
    func buildSteps(from _: ScorePerformancePlan) -> PracticeStepBuildResult {
        PracticeStepBuildResult(steps: [], unsupportedNoteCount: 0)
    }
}

private struct MissingMeasureParser: MusicXMLParserProtocol {
    func parse(data: Data) throws -> MusicXMLScore {
        var score = try MusicXMLParser().parse(data: data)
        score.measures = []
        return score
    }

    func parse(fileURL: URL) throws -> MusicXMLScore {
        try parse(data: Data(contentsOf: fileURL))
    }
}

private actor PreparationDiagnosticsReporter: DiagnosticsReporting {
    func record(_ event: DiagnosticEvent) -> DiagnosticRecordResult {
        DiagnosticRecordResult(persistedForExport: false)
    }
}
