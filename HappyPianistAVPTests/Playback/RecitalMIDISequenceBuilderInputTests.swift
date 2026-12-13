import ScorePerformance
@testable import HappyPianistAVP
import Testing

@Test func sequenceBuilderRejectsInvalidChannelAndNonfiniteTime() {
    let note = ScorePerformanceChannelEvent(timeSeconds: 0, kind: .noteOn(midi: 60, velocity: 96))
    #expect(throws: RecitalMIDISequenceBuilderError.invalidChannel) {
        try RecitalMIDISequenceBuilder(midiChannel: 16).buildSequence(from: [note])
    }
    for timestamp in [Double.nan, .infinity, -.infinity] {
        #expect(throws: RecitalMIDISequenceBuilderError.invalidTimestamp) {
            try RecitalMIDISequenceBuilder().buildSequence(from: [
                .init(timeSeconds: timestamp, kind: .noteOff(midi: 60)),
            ])
        }
    }
}

@Test func sequenceBuilderRejectsInvalidSourceValuesBeforeQuantization() {
    let invalid: [ScorePerformanceChannelEvent.Kind] = [
        .noteOn(midi: -1, velocity: 80),
        .noteOff(midi: 128),
        .polyPressure(midi: 256, value: 80),
        .controlChange(controller: 64, value: 255),
        .controlChange(controller: 128, value: 0),
        .pitchBend(value: 0x4000),
    ]
    for kind in invalid {
        #expect(throws: RecitalMIDISequenceBuilderError.invalidMIDIValue) {
            try RecitalMIDISequenceBuilder().buildSequence(from: [.init(timeSeconds: 0, kind: kind)])
        }
    }
}

@Test func sequenceBuilderPreservesEmptyAndNegativeLeadInContract() throws {
    let builder = RecitalMIDISequenceBuilder()
    let empty = try builder.buildSequence(from: [])
    #expect(empty.durationSeconds == 0)
    #expect(empty.events.isEmpty)
    #expect(!empty.midiData.isEmpty)
    let events: [ScorePerformanceChannelEvent] = [
        .init(timeSeconds: -0.125, kind: .noteOn(midi: 60, velocity: 80)),
        .init(timeSeconds: 0.25, kind: .noteOff(midi: 60)),
    ]
    let sequence = try builder.buildSequence(from: events)
    #expect(sequence.events == events)
    #expect(sequence.durationSeconds == 0.25)
    #expect(!sequence.midiData.isEmpty)
}

@Test(arguments: [UInt8(64), 66, 67, 1, 7, 11, 123])
func sequenceBuilderQuantizesOnlyLocalSamplerPedals(controller: UInt8) throws {
    let source = (0...127).map { value in
        ScorePerformanceChannelEvent(timeSeconds: Double(value) / 4,
            kind: .controlChange(controller: controller, value: UInt8(value)))
    }
    let binary = [64, 66, 67].contains(Int(controller))
    let rendered = (0...127).map { value in
        ScorePerformanceChannelEvent(timeSeconds: Double(value) / 4,
            kind: .controlChange(controller: controller, value: UInt8(binary ? (value >= 64 ? 127 : 0) : value)))
    }
    let builder = RecitalMIDISequenceBuilder()
    let result = try builder.buildSequence(from: source)
    let expected = try builder.buildSequence(from: rendered)
    #expect(result.events == source)
    #expect(result.midiData == expected.midiData)
    #expect(result.outputApproximations == (binary ? (1...126).map { value in
        PerformanceOutputApproximation(controllerNumber: controller, sourceValue: UInt8(value),
            renderedValue: value >= 64 ? 127 : 0)
    } : []))
}
