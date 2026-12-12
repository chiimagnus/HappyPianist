import Foundation
import MusicCore
import Testing

private func sourceID(_ ordinal: Int = 0) -> ScoreSourceNoteID {
    ScoreSourceNoteID(
        partID: "P1",
        sourceMeasureIndex: 1,
        sourceMeasureNumberToken: "2",
        staff: 1,
        voice: 1,
        sourceOrdinal: ordinal
    )
}

@Test func writtenPitchAndOccurrenceKeepWireIdentity() throws {
    let pitch = ScoreWrittenPitch(step: "c", octave: 4, alter: 0.5, accidentalToken: "quarter-sharp")
    #expect(pitch.step == "C")
    let encoded = try JSONEncoder().encode(pitch)
    let fields = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    #expect(Set(fields.keys) == ["step", "octave", "alter", "accidentalToken"])
    #expect(try JSONDecoder().decode(ScoreWrittenPitch.self, from: encoded) == pitch)
    let source = sourceID()
    let occurrence = ScoreNoteOccurrenceID(sourceID: source, occurrenceIndex: 2)
    let event = ScorePerformanceNoteEventID(performedNoteID: occurrence, generatedOrdinal: 3)
    #expect(source.description == "P1:1:2:1:1:0")
    #expect(event.description == "\(occurrence.description)#3")
    #expect(try JSONDecoder().decode(ScorePerformanceNoteEventID.self, from: JSONEncoder().encode(event)) == event)
    #expect(ScoreTimebase.ticksPerQuarter == 3_840)
}

@Test func staticNotationNeedsNoPerformancePlan() {
    let source = sourceID()
    let note = ScoreNotationProjection.SourceNote(
        id: source,
        chordID: source,
        writtenOnTick: 0,
        writtenDurationTicks: 3_840,
        writtenPitch: .init(step: "C", octave: 4),
        writtenRhythm: .init(noteType: .quarter)
    )
    let staticScore = ScoreNotationProjection(sourceNotes: [note])
    #expect(staticScore.sourceNotes == [note])
    #expect(staticScore.performedOccurrences.count == 1)
    #expect(staticScore.performedOccurrences.first?.performanceEventIDs == [])
    #expect(staticScore.performedOccurrences.first?.sourceNoteID == source)
    #expect(staticScore.performedOccurrences.first?.handAssignment == .unknown)
    #expect(ScoreNotationProjection.Overlay.empty.activeEventIDs.isEmpty)

    let repeatID = ScoreNoteOccurrenceID(sourceID: source, occurrenceIndex: 1)
    let event = ScorePerformanceNoteEventID(performedNoteID: repeatID, generatedOrdinal: nil)
    let repeatOccurrence = ScoreNotationProjection.PerformedOccurrence(
        id: repeatID, sourceNoteID: source, performanceEventIDs: [event],
        writtenOnTick: 15_360, handAssignment: .init(hand: .right, provenance: .score)
    )
    let repeated = ScoreNotationProjection(
        sourceNotes: [note],
        performedOccurrences: staticScore.performedOccurrences + [repeatOccurrence]
    )
    let overlay = ScoreNotationProjection.Overlay(activeEventIDs: [event], activeTickRange: 15_360..<19_200)
    #expect(repeated.sourceNotes == staticScore.sourceNotes)
    #expect(repeated.performedOccurrences.count == 2)
    #expect(repeated.performedOccurrences.last?.performanceEventIDs == [event])
    #expect(overlay.activeEventIDs == [event])
}

@Test func meterAndAttributesRetainStaffScope() {
    let global = ScoreEventScope(partID: "P1", staff: nil, voice: nil)
    let lower = ScoreEventScope(partID: "P1", staff: 2, voice: nil)
    let additive = ScoreMeter(
        components: [.init(beatGroups: [3, 2, 3], beatType: 8)],
        symbol: nil, isSenzaMisura: false, approximation: nil
    )
    let timeline = ScoreAttributeTimeline(
        timeSignatureEvents: [
            .init(tick: 0, meter: additive, scope: global),
            .init(tick: 3_840, beats: 3, beatType: 4, scope: lower)
        ],
        keySignatureEvents: [],
        clefEvents: []
    )
    #expect(timeline.meter(atTick: 3_840, partID: "P1", staffNumber: 1) == additive)
    #expect(timeline.meter(atTick: 3_840, partID: "P1", staffNumber: 2)?.displayText == "3/4")
    #expect(timeline.meter(atTick: 0, partID: "P2", staffNumber: 1) == nil)
}

@Test func hiddenClefStateIsIndependentOfInkAndStaffScope() {
    let scope = ScoreEventScope(partID: "P1", staff: 2, voice: nil)
    let clef = ScoreClef(signToken: "F", line: 4, octaveChange: 3, numberToken: "2",
        style: .init(position: .init(relativeY: 7)), isPrintObjectVisible: false)
    let event = ScoreClefEvent(tick: 3840, clef: clef, scope: scope)
    let upper = ScoreClefEvent(tick: 0, signToken: "G", line: 2, octaveChange: nil,
        numberToken: nil, scope: .init(partID: "P1", staff: 1, voice: nil))
    let timeline = ScoreAttributeTimeline(timeSignatureEvents: [], keySignatureEvents: [],
        clefEvents: [event, upper])
    #expect(timeline.clef(atTick: 3840, partID: "P1", staffNumber: 2)?.clef == clef)
    #expect(timeline.clef(atTick: 3840, partID: "P1", staffNumber: 1)?.clef == upper.clef)
    #expect(!clef.isPrintObjectVisible && clef.line == 4 && clef.octaveChange == 3)
    #expect(upper.clef.isPrintObjectVisible)
    #expect(!ScoreClef(signToken: "none", line: nil, octaveChange: nil,
        numberToken: nil, isPrintObjectVisible: false).isPrintObjectVisible)
}

@Test func omittedRhythmTypeUsesExactRationalDuration() {
    for (index, type) in ScoreNoteType.allCases.enumerated() {
        for dots in 0...3 {
            for (actual, normal) in [(1, 1), (3, 2), (7, 4), (15, 8)] {
                let units = (1 << index) * ((1 << (dots + 1)) - 1) * normal
                let divisions = 256 * (1 << dots) * actual
                let rhythm = ScoreWrittenRhythm(noteType: nil, dotCount: dots,
                    timeModification: .init(actualNotes: actual, normalNotes: normal),
                    omittedTypeDuration: .init(units: units, unitsPerQuarter: divisions))
                #expect(rhythm.noteType == nil)
                #expect(rhythm.resolvedNoteType == type)
            }
        }
    }
    #expect(ScoreWrittenRhythm(noteType: nil, omittedTypeDuration: .init(units: Int.max, unitsPerQuarter: Int.max)).resolvedNoteType == .quarter)
    #expect(ScoreWrittenRhythm(noteType: nil, dotCount: 2, omittedTypeDuration: .init(units: 3, unitsPerQuarter: 1)).resolvedNoteType == nil)
    #expect(ScoreWrittenRhythm(noteType: nil, omittedTypeDuration: .init(units: 10001, unitsPerQuarter: 10000)).resolvedNoteType == nil)
    #expect(ScoreWrittenRhythm(noteType: nil, timeModification: .init(actualNotes: 0, normalNotes: 2),
        omittedTypeDuration: .init(units: 1, unitsPerQuarter: 1)).resolvedNoteType == nil)
    #expect(ScoreWrittenRhythm(noteType: nil).resolvedNoteType == nil)
    #expect(ScoreWrittenRhythm(noteType: .eighth, omittedTypeDuration: .init(units: 3, unitsPerQuarter: 1)).resolvedNoteType == .eighth)
}

@Test(arguments: [true, false])
func additionalClefDoesNotReplaceEffectiveStaffState(auxiliaryFirst: Bool) {
    let scope = ScoreEventScope(partID: "P1", staff: 1, voice: nil)
    let primary = ScoreClefEvent(tick: 0, signToken: "C", line: 3, octaveChange: nil,
        numberToken: "1", scope: scope, isAdditional: false)
    let auxiliary = ScoreClefEvent(tick: 0, signToken: "G", line: 5, octaveChange: 1,
        numberToken: "1", scope: scope, style: .init(symbolSize: .cue), isAdditional: true)
    let later = ScoreClefEvent(tick: 3840, signToken: "F", line: 1, octaveChange: nil,
        numberToken: "1", scope: scope, isAdditional: true, isPrintObjectVisible: false)
    let events = (auxiliaryFirst ? [auxiliary, primary] : [primary, auxiliary]) + [later]
    let timeline = ScoreAttributeTimeline(timeSignatureEvents: [], keySignatureEvents: [], clefEvents: events)
    #expect(!primary.clef.isAdditional && auxiliary.clef.isAdditional && later.clef.isAdditional)
    #expect(auxiliary.clef.isPrintObjectVisible && !later.clef.isPrintObjectVisible)
    for tick in [0, 3840, 7680] {
        #expect(timeline.clef(atTick: tick, partID: "P1", staffNumber: 1) == primary)
        #expect(timeline.clef(atTick: tick, partID: "P1", staffNumber: 2) == nil)
    }
    let onlyAuxiliary = ScoreAttributeTimeline(timeSignatureEvents: [], keySignatureEvents: [],
        clefEvents: [auxiliary, later])
    #expect(onlyAuxiliary.clef(atTick: 7680, partID: "P1", staffNumber: 1) == nil)
}
