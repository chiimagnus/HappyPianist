import AudioToolbox
import Foundation

/// An already scheduled MIDI 1.0 channel message. Time is in quarter-note beats,
/// not seconds. The low nibble of status is the zero-based MIDI channel.
public struct MIDIFileChannelEvent: Equatable, Sendable {
    public let beat: Double
    public let status: UInt8
    public let data1: UInt8
    public let data2: UInt8

    public init(beat: Double, status: UInt8, data1: UInt8, data2: UInt8 = 0) {
        self.beat = beat
        self.status = status
        self.data1 = data1
        self.data2 = data2
    }
}

public enum MIDIFileEncodingError: LocalizedError, Equatable, Sendable {
    case invalidResolution
    case invalidTempo
    case invalidTrackCount
    case invalidEvent(track: Int, index: Int)
    case sequenceCreateFailed(status: Int32)
    case tempoTrackMissing
    case trackCreateFailed(status: Int32)
    case eventInsertFailed(status: Int32)
    case exportFailed(status: Int32)

    public var errorDescription: String? {
        switch self {
        case .invalidResolution: "Invalid SMF ticks-per-quarter resolution."
        case .invalidTempo: "The tempo is outside the SMF tempo range."
        case .invalidTrackCount: "Invalid SMF track count."
        case let .invalidEvent(track, index): "Invalid or unordered MIDI event at track \(track), index \(index)."
        case let .sequenceCreateFailed(status): "MusicSequence creation failed: \(status)."
        case .tempoTrackMissing: "The tempo track is missing."
        case let .trackCreateFailed(status): "MusicTrack creation failed: \(status)."
        case let .eventInsertFailed(status): "MIDI event insertion failed: \(status)."
        case let .exportFailed(status): "SMF encoding failed: \(status)."
        }
    }
}

/// Encodes ordered channel-event tracks with one constant tempo using AudioToolbox.
/// This does not interpret notes, sort simultaneous events, or own playback policy.
public struct MIDIFileEncoder: Sendable {
    public init() {}

    public func encode(
        ticksPerQuarter: Int,
        quarterBPM: Double,
        tracks: [[MIDIFileChannelEvent]]
    ) throws -> Data {
        guard (1...Int(Int16.max)).contains(ticksPerQuarter) else {
            throw MIDIFileEncodingError.invalidResolution
        }
        let microseconds = 60_000_000 / quarterBPM
        guard quarterBPM.isFinite, (1...16_777_215).contains(microseconds) else {
            throw MIDIFileEncodingError.invalidTempo
        }
        // Format 1 includes a separate tempo track.
        guard !tracks.isEmpty, tracks.count < Int(UInt16.max) else {
            throw MIDIFileEncodingError.invalidTrackCount
        }
        for (trackIndex, events) in tracks.enumerated() {
            var previousBeat = 0.0
            for (index, event) in events.enumerated() {
                let deltaTicks = (event.beat - previousBeat) * Double(ticksPerQuarter)
                guard event.beat.isFinite, event.beat >= previousBeat,
                      deltaTicks <= Double(0x0FFF_FFFF),
                      (0x80...0xEF).contains(event.status),
                      event.data1 <= 127, event.data2 <= 127
                else {
                    throw MIDIFileEncodingError.invalidEvent(track: trackIndex, index: index)
                }
                previousBeat = event.beat
            }
        }

        var sequence: MusicSequence?
        let createStatus = NewMusicSequence(&sequence)
        guard createStatus == noErr, let sequence else {
            throw MIDIFileEncodingError.sequenceCreateFailed(status: createStatus)
        }
        defer { DisposeMusicSequence(sequence) }

        var tempoTrack: MusicTrack?
        MusicSequenceGetTempoTrack(sequence, &tempoTrack)
        guard let tempoTrack else { throw MIDIFileEncodingError.tempoTrackMissing }
        let tempoStatus = MusicTrackNewExtendedTempoEvent(tempoTrack, 0, quarterBPM)
        guard tempoStatus == noErr else {
            throw MIDIFileEncodingError.eventInsertFailed(status: tempoStatus)
        }

        for events in tracks {
            var track: MusicTrack?
            let trackStatus = MusicSequenceNewTrack(sequence, &track)
            guard trackStatus == noErr, let track else {
                throw MIDIFileEncodingError.trackCreateFailed(status: trackStatus)
            }
            for event in events {
                var message = MIDIChannelMessage(
                    status: event.status, data1: event.data1, data2: event.data2, reserved: 0
                )
                let status = MusicTrackNewMIDIChannelEvent(track, event.beat, &message)
                guard status == noErr else { throw MIDIFileEncodingError.eventInsertFailed(status: status) }
            }
        }

        var data: Unmanaged<CFData>?
        let status = MusicSequenceFileCreateData(sequence, .midiType, .eraseFile, Int16(ticksPerQuarter), &data)
        guard status == noErr, let data else { throw MIDIFileEncodingError.exportFailed(status: status) }
        return data.takeRetainedValue() as Data
    }
}
