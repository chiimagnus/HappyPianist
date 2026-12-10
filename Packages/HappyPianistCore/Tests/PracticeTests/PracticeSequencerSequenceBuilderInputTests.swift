import Practice
import Testing

@Test func sequenceBuilderRejectsInvalidChannelAndNonfiniteTime() {
    let note = PracticeSequencerMIDIEvent(timeSeconds: 0, kind: .noteOn(midi: 60, velocity: 96))
    #expect(throws: PracticeSequencerSequenceBuilderError.invalidChannel) {
        try PracticeSequencerSequenceBuilder(midiChannel: 16).buildSequence(from: [note])
    }
    for timestamp in [Double.nan, .infinity, -.infinity] {
        #expect(throws: PracticeSequencerSequenceBuilderError.invalidTimestamp) {
            try PracticeSequencerSequenceBuilder().buildSequence(from: [
                .init(timeSeconds: timestamp, kind: .noteOff(midi: 60)),
            ])
        }
    }
}

@Test func sequenceBuilderRejectsInvalidSourceValuesBeforeQuantization() {
    let invalid: [PracticeSequencerMIDIEvent.Kind] = [
        .noteOn(midi: -1, velocity: 80),
        .noteOff(midi: 128),
        .polyPressure(midi: 256, value: 80),
        .controlChange(controller: 64, value: 255),
        .controlChange(controller: 128, value: 0),
        .pitchBend(value: 0x4000),
    ]
    for kind in invalid {
        #expect(throws: PracticeSequencerSequenceBuilderError.invalidMIDIValue) {
            try PracticeSequencerSequenceBuilder().buildSequence(from: [.init(timeSeconds: 0, kind: kind)])
        }
    }
}

@Test func sequenceBuilderPreservesEmptyAndNegativeLeadInContract() throws {
    let builder = PracticeSequencerSequenceBuilder()
    let empty = try builder.buildSequence(from: [])
    #expect(empty.durationSeconds == 0)
    #expect(empty.events.isEmpty)
    #expect(!empty.midiData.isEmpty)
    let events: [PracticeSequencerMIDIEvent] = [
        .init(timeSeconds: -0.125, kind: .noteOn(midi: 60, velocity: 80)),
        .init(timeSeconds: 0.25, kind: .noteOff(midi: 60)),
    ]
    let sequence = try builder.buildSequence(from: events)
    #expect(sequence.events == events)
    #expect(sequence.durationSeconds == 0.25)
    #expect(!sequence.midiData.isEmpty)
}
