import MIDIFile
import MusicCore
import Foundation
import MusicXML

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

public struct PracticeSequencerSequence: Sendable {
    public let midiData: Data
    public let durationSeconds: TimeInterval
    public let events: [PracticeSequencerMIDIEvent]
    public let outputApproximations: [PerformanceOutputApproximation]

    public init(
        midiData: Data,
        durationSeconds: TimeInterval,
        events: [PracticeSequencerMIDIEvent],
        outputApproximations: [PerformanceOutputApproximation] = []
    ) {
        self.midiData = midiData
        self.durationSeconds = durationSeconds
        self.events = events
        self.outputApproximations = outputApproximations
    }
}

public struct PracticeSequencerMIDIEvent: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case noteOn(midi: Int, velocity: UInt8)
        case noteOff(midi: Int)
        case controlChange(controller: UInt8, value: UInt8)
        case pitchBend(value: UInt16)
        case programChange(program: UInt8)
        case channelPressure(value: UInt8)
        case polyPressure(midi: Int, value: UInt8)
    }

    public let sourceEventID: String?
    public let timeSeconds: TimeInterval
    public let kind: Kind

    public init(
        sourceEventID: String? = nil,
        timeSeconds: TimeInterval,
        kind: Kind
    ) {
        self.sourceEventID = sourceEventID
        self.timeSeconds = timeSeconds
        self.kind = kind
    }
}

public enum PracticeSequencerSequenceBuilderError: LocalizedError, Equatable, Sendable {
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

public struct PracticeSequencerSequenceBuilder {
    private let midiChannel: UInt8

    public init(midiChannel: UInt8 = 0) {
        self.midiChannel = midiChannel
    }

    public func buildPerformanceEventSchedule(
        timeline: AutoplayPerformanceTimeline,
        tempoMap: MusicXMLTempoMap,
        startTick: Int,
        leadInSeconds: TimeInterval = 0,
        endTick: Int? = nil
    ) -> [PracticeSequencerMIDIEvent] {
        let baseTick = max(0, startTick)
        let baseSeconds = tempoMap.timeSeconds(atTick: baseTick)

        let startIndex = timeline.firstEventIndex(atOrAfter: baseTick)
        var pausePrefixSeconds: TimeInterval = 0

        var schedule: [PracticeSequencerMIDIEvent] = []
        schedule.reserveCapacity(128)

        var openNotes: [String: Int] = [:]
        for event in timeline.events[startIndex...] {
            if let endTick {
                if event.tick > endTick { break }
                if event.tick == endTick {
                    switch event.kind {
                    case .pauseSeconds, .noteOff:
                        break
                    case .controlChange, .tempo, .noteOn, .advanceStep, .advanceGuide:
                        continue
                    }
                }
            }

            switch event.kind {
            case let .pauseSeconds(seconds):
                pausePrefixSeconds += seconds

            case let .noteOff(midi):
                schedule.append(
                    PracticeSequencerMIDIEvent(
                        sourceEventID: event.sourceEventID,
                        timeSeconds: tempoMap
                            .timeSeconds(atTick: event.tick) - baseSeconds + pausePrefixSeconds + leadInSeconds,
                        kind: .noteOff(midi: midi)
                    )
                )
                openNotes.removeValue(forKey: event.sourceEventID ?? "timeline:\(event.id)")

            case let .controlChange(controller, value):
                schedule.append(
                    PracticeSequencerMIDIEvent(
                        sourceEventID: event.sourceEventID,
                        timeSeconds: tempoMap
                            .timeSeconds(atTick: event.tick) - baseSeconds + pausePrefixSeconds + leadInSeconds,
                        kind: .controlChange(controller: controller, value: value)
                    )
                )

            case let .noteOn(midi, velocity):
                schedule.append(
                    PracticeSequencerMIDIEvent(
                        sourceEventID: event.sourceEventID,
                        timeSeconds: tempoMap
                            .timeSeconds(atTick: event.tick) - baseSeconds + pausePrefixSeconds + leadInSeconds,
                        kind: .noteOn(midi: midi, velocity: velocity)
                    )
                )
                openNotes[event.sourceEventID ?? "timeline:\(event.id)"] = midi

            case .tempo, .advanceStep, .advanceGuide:
                continue
            }
        }

        if let endTick {
            let endSeconds = tempoMap.timeSeconds(atTick: endTick) - baseSeconds
                + pausePrefixSeconds + leadInSeconds
            for (sourceEventID, midi) in openNotes.sorted(by: { $0.key < $1.key }) {
                schedule.append(PracticeSequencerMIDIEvent(
                    sourceEventID: sourceEventID,
                    timeSeconds: endSeconds,
                    kind: .noteOff(midi: midi)
                ))
            }
        }

        return schedule
    }

    public func buildSequence(from schedule: [PracticeSequencerMIDIEvent]) throws -> PracticeSequencerSequence {
        guard midiChannel < 16 else { throw PracticeSequencerSequenceBuilderError.invalidChannel }
        guard schedule.allSatisfy({ $0.timeSeconds.isFinite }) else {
            throw PracticeSequencerSequenceBuilderError.invalidTimestamp
        }
        let sortedSchedule = schedule.enumerated().sorted { lhs, rhs in
            if lhs.element.timeSeconds != rhs.element.timeSeconds {
                return lhs.element.timeSeconds < rhs.element.timeSeconds
            }
            if eventPriority(lhs.element.kind) != eventPriority(rhs.element.kind) {
                return eventPriority(lhs.element.kind) < eventPriority(rhs.element.kind)
            }
            return lhs.offset < rhs.offset
        }.map(\.element)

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
        return PracticeSequencerSequence(
            midiData: data,
            durationSeconds: max(0, sortedSchedule.last?.timeSeconds ?? 0),
            events: sortedSchedule,
            outputApproximations: outputApproximations
        )
    }

    private func fileEvent(
        for event: PracticeSequencerMIDIEvent
    ) throws -> (event: MIDIFileChannelEvent, approximation: PerformanceOutputApproximation?) {
        let beat = max(0, event.timeSeconds)
        func channelEvent(_ status: UInt8, _ data1: UInt8, _ data2: UInt8 = 0) -> MIDIFileChannelEvent {
            MIDIFileChannelEvent(beat: beat, status: status | midiChannel, data1: data1, data2: data2)
        }
        func noteNumber(_ midi: Int) throws -> UInt8 {
            guard (0...127).contains(midi) else { throw PracticeSequencerSequenceBuilderError.invalidMIDIValue }
            return UInt8(midi)
        }
        switch event.kind {
        case let .noteOn(midi, velocity):
            return (channelEvent(0x90, try noteNumber(midi), velocity), nil)
        case let .noteOff(midi):
            return (channelEvent(0x80, try noteNumber(midi)), nil)
        case let .controlChange(controller, value):
            guard controller < 128, value < 128 else { throw PracticeSequencerSequenceBuilderError.invalidMIDIValue }
            let renderedValue: UInt8
            switch controller {
            case MusicXMLPedalController.damper.rawValue,
                 MusicXMLPedalController.sostenuto.rawValue,
                 MusicXMLPedalController.soft.rawValue:
                // The recital's local sampler uses binary pedal states.
                renderedValue = value >= 64 ? 127 : 0
            default:
                renderedValue = value
            }
            let approximation = renderedValue == value ? nil : PerformanceOutputApproximation(
                controllerNumber: controller, sourceValue: value, renderedValue: renderedValue
            )
            return (channelEvent(0xB0, controller, renderedValue), approximation)
        case let .pitchBend(value):
            guard value <= 0x3FFF else { throw PracticeSequencerSequenceBuilderError.invalidMIDIValue }
            return (channelEvent(0xE0, UInt8(value & 0x7F), UInt8(value >> 7)), nil)
        case let .programChange(program):
            return (channelEvent(0xC0, program), nil)
        case let .channelPressure(value):
            return (channelEvent(0xD0, value), nil)
        case let .polyPressure(midi, value):
            return (channelEvent(0xA0, try noteNumber(midi), value), nil)
        }
    }

    private func eventPriority(_ kind: PracticeSequencerMIDIEvent.Kind) -> Int {
        switch kind {
        case .noteOff:
            0
        case .controlChange, .programChange, .pitchBend, .channelPressure, .polyPressure:
            1
        case .noteOn:
            2
        }
    }
}
