import MIDIFile
import MusicCore
import Foundation
import ScorePerformance

public struct PerformanceOutputApproximation: Equatable, Sendable {
    public let controllerNumber: UInt8
    public let sourceValue: UInt8
    public let renderedValue: UInt8

    public init(controllerNumber: UInt8, sourceValue: UInt8, renderedValue: UInt8) {
        self.controllerNumber = controllerNumber
        self.sourceValue = sourceValue
        self.renderedValue = renderedValue
    }
}

public struct RecitalMIDISequence: Sendable {
    public let midiData: Data
    public let durationSeconds: TimeInterval
    public let events: [ScorePerformanceChannelEvent]
    public let outputApproximations: [PerformanceOutputApproximation]

    public init(
        midiData: Data,
        durationSeconds: TimeInterval,
        events: [ScorePerformanceChannelEvent],
        outputApproximations: [PerformanceOutputApproximation] = []
    ) {
        self.midiData = midiData
        self.durationSeconds = durationSeconds
        self.events = events
        self.outputApproximations = outputApproximations
    }
}

public enum RecitalMIDISequenceBuilderError: LocalizedError, Equatable, Sendable {
    case invalidChannel
    case invalidTimestamp
    case invalidMIDIValue

    public var errorDescription: String? {
        switch self {
        case .invalidChannel: "MIDI 通道必须在 0–15 范围内。"
        case .invalidTimestamp: "MIDI 事件时间必须是有限数值。"
        case .invalidMIDIValue: "MIDI 事件值超出有效范围。"
        }
    }
}

public struct RecitalMIDISequenceBuilder {
    private let midiChannel: UInt8

    public init(midiChannel: UInt8 = 0) {
        self.midiChannel = midiChannel
    }

    public func buildSequence(from schedule: [ScorePerformanceChannelEvent]) throws -> RecitalMIDISequence {
        guard midiChannel < 16 else { throw RecitalMIDISequenceBuilderError.invalidChannel }
        guard schedule.allSatisfy({ $0.timeSeconds.isFinite }) else {
            throw RecitalMIDISequenceBuilderError.invalidTimestamp
        }
        let sortedSchedule = ScorePerformanceChannelEvent.playbackOrdered(schedule)

        var channelEvents: [MIDIFileChannelEvent] = []
        channelEvents.reserveCapacity(sortedSchedule.count)
        var outputApproximations: [PerformanceOutputApproximation] = []
        for event in sortedSchedule {
            let result = try fileEvent(for: event)
            channelEvents.append(result.event)
            if let approximation = result.approximation {
                outputApproximations.append(approximation)
            }
        }

        // Playback has already resolved musical timing to seconds. With 60 BPM,
        // a quarter-note beat represents exactly one second in the exported SMF.
        let data = try MIDIFileEncoder().encode(
            ticksPerQuarter: ScoreTimebase.ticksPerQuarter,
            quarterBPM: 60,
            tracks: [channelEvents]
        )
        return RecitalMIDISequence(
            midiData: data,
            durationSeconds: max(0, sortedSchedule.last?.timeSeconds ?? 0),
            events: sortedSchedule,
            outputApproximations: outputApproximations
        )
    }

    private func fileEvent(
        for event: ScorePerformanceChannelEvent
    ) throws -> (event: MIDIFileChannelEvent, approximation: PerformanceOutputApproximation?) {
        let beat = max(0, event.timeSeconds)
        func channelEvent(_ status: UInt8, _ data1: UInt8, _ data2: UInt8 = 0) -> MIDIFileChannelEvent {
            MIDIFileChannelEvent(beat: beat, status: status | midiChannel, data1: data1, data2: data2)
        }
        func noteNumber(_ midi: Int) throws -> UInt8 {
            guard (0...127).contains(midi) else { throw RecitalMIDISequenceBuilderError.invalidMIDIValue }
            return UInt8(midi)
        }
        switch event.kind {
        case let .noteOn(midi, velocity):
            return (channelEvent(0x90, try noteNumber(midi), velocity), nil)
        case let .noteOff(midi):
            return (channelEvent(0x80, try noteNumber(midi)), nil)
        case let .controlChange(controller, value):
            guard controller < 128, value < 128 else { throw RecitalMIDISequenceBuilderError.invalidMIDIValue }
            let renderedValue: UInt8
            switch controller {
            case 64, 66, 67:
                // The recital's local sampler uses binary pedal states.
                renderedValue = PianoPedalSwitch.binaryOutputValue(value)
            default:
                renderedValue = value
            }
            let approximation = renderedValue == value ? nil : PerformanceOutputApproximation(
                controllerNumber: controller, sourceValue: value, renderedValue: renderedValue
            )
            return (channelEvent(0xB0, controller, renderedValue), approximation)
        case let .pitchBend(value):
            guard value <= 0x3FFF else { throw RecitalMIDISequenceBuilderError.invalidMIDIValue }
            return (channelEvent(0xE0, UInt8(value & 0x7F), UInt8(value >> 7)), nil)
        case let .programChange(program):
            return (channelEvent(0xC0, program), nil)
        case let .channelPressure(value):
            return (channelEvent(0xD0, value), nil)
        case let .polyPressure(midi, value):
            return (channelEvent(0xA0, try noteNumber(midi), value), nil)
        }
    }

}
