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
    case outputTooLarge

    public var errorDescription: String? {
        switch self {
        case .invalidResolution: "Invalid SMF time division."
        case .invalidTempo: "The tempo is outside the SMF tempo range."
        case .invalidTrackCount: "Invalid SMF track count."
        case let .invalidEvent(track, index): "Invalid or unordered MIDI event at track \(track), index \(index)."
        case .outputTooLarge: "The encoded file or track exceeds its size limit."
        }
    }
}

/// Synchronous SMF encoding. Track order and event order come from the caller.
public struct MIDIFileEncoder: Sendable {
    public struct Event: Equatable, Sendable {
        public let tick: UInt64
        public let message: MIDIFileDocument.Message

        public init(tick: UInt64, message: MIDIFileDocument.Message) {
            self.tick = tick
            self.message = message
        }
    }

    public let maximumFileBytes: Int

    public init(maximumFileBytes: Int = 64 * 1_024 * 1_024) {
        self.maximumFileBytes = maximumFileBytes
    }

    /// Encode absolute integer ticks. An explicit end-of-track can preserve a trailing rest.
    /// If absent, an end-of-track is emitted at the last event's tick, or zero for an empty track.
    public func encode(
        format: MIDIFileDocument.Format,
        division: MIDIFileDocument.Division,
        tracks: [[Event]]
    ) throws -> Data {
        var writer = try SMFWriter(format: format, division: division, trackCount: tracks.count, limit: maximumFileBytes)
        for (index, track) in tracks.enumerated() {
            writer.beginTrack(index)
            for event in track {
                try writer.write(event.tick, event.message)
            }
            try writer.endTrack()
        }
        return writer.data
    }

    /// Constant-tempo playback adapter. Round each absolute position to the nearest
    /// tick and tempo to the nearest microsecond per quarter, with halves rounded up.
    public func encode(
        ticksPerQuarter: Int,
        quarterBPM: Double,
        tracks: [[MIDIFileChannelEvent]]
    ) throws -> Data {
        try Task.checkCancellation()
        guard (1...Int(Int16.max)).contains(ticksPerQuarter) else {
            throw MIDIFileEncodingError.invalidResolution
        }
        let microseconds = 60_000_000 / quarterBPM
        guard quarterBPM.isFinite, (1...16_777_215).contains(microseconds) else {
            throw MIDIFileEncodingError.invalidTempo
        }
        guard !tracks.isEmpty, tracks.count < Int(UInt16.max) else {
            throw MIDIFileEncodingError.invalidTrackCount
        }
        var writer = try SMFWriter(format: .simultaneousTracks, division: .ticksPerQuarter(UInt16(ticksPerQuarter)),
                                   trackCount: tracks.count + 1, limit: maximumFileBytes)
        writer.beginTrack(0)
        try writer.write(0, .tempo(microsecondsPerQuarter: UInt32(microseconds.rounded())))
        try writer.endTrack()
        for (trackIndex, track) in tracks.enumerated() {
            // Errors refer to the supplied channel tracks, excluding the generated tempo track.
            writer.beginTrack(trackIndex)
            var previousBeat = 0.0
            for (index, event) in track.enumerated() {
                guard event.beat >= previousBeat,
                      let tick = UInt64(exactly: (event.beat * Double(ticksPerQuarter)).rounded()),
                      let kind = MIDIFileDocument.ChannelMessage.Kind(rawValue: event.status & 0xF0),
                      kind.hasData2 || event.data2 == 0 else {
                    throw MIDIFileEncodingError.invalidEvent(track: trackIndex, index: index)
                }
                try writer.write(tick, .channel(.init(kind: kind, channel: event.status & 0x0F,
                                                       data1: event.data1, data2: kind.hasData2 ? event.data2 : nil)))
                previousBeat = event.beat
            }
            try writer.endTrack()
        }
        return writer.data
    }
}

private extension MIDIFileDocument.ChannelMessage.Kind {
    var hasData2: Bool { self != .programChange && self != .channelPressure }
}

private struct SMFWriter {
    typealias Failure = MIDIFileEncodingError

    let limit: Int
    private let format: MIDIFileDocument.Format
    private(set) var data = Data()
    private var track = 0
    private var trackStart = 0
    private var index = 0
    private var tick: UInt64 = 0
    private var runningStatus: UInt8?
    private var unfinishedPacket: Int?
    private var hasTransmission = false
    private var hasSequenceNumber = false
    private var ended = false

    private var invalid: Failure { .invalidEvent(track: track, index: index) }

    init(format: MIDIFileDocument.Format, division: MIDIFileDocument.Division, trackCount: Int, limit: Int) throws {
        try Task.checkCancellation()
        guard (1...Int(UInt16.max)).contains(trackCount), format != .singleTrack || trackCount == 1 else {
            throw Failure.invalidTrackCount
        }
        let word: UInt16
        switch division {
        case let .ticksPerQuarter(value):
            guard value > 0, value < 0x8000 else { throw Failure.invalidResolution }
            word = value
        case let .smpte(rate, ticksPerFrame):
            guard ticksPerFrame > 0 else { throw Failure.invalidResolution }
            word = UInt16(UInt8(bitPattern: rate.rawValue)) << 8 | UInt16(ticksPerFrame)
        }
        // Header plus at least a chunk header and end-of-track per track.
        guard limit >= 14 + 12 * trackCount else { throw Failure.outputTooLarge }
        self.limit = limit
        self.format = format
        data.append(contentsOf: [0x4D, 0x54, 0x68, 0x64, 0, 0, 0, 6, 0, UInt8(format.rawValue),
                                 UInt8(trackCount >> 8), UInt8(truncatingIfNeeded: trackCount),
                                 UInt8(word >> 8), UInt8(truncatingIfNeeded: word)])
    }

    mutating func beginTrack(_ ordinal: Int) {
        track = ordinal
        index = 0
        tick = 0
        runningStatus = nil
        hasTransmission = false
        if format == .independentSequences { hasSequenceNumber = false }
        ended = false
        data.append(contentsOf: [0x4D, 0x54, 0x72, 0x6B, 0, 0, 0, 0])
        trackStart = data.count
    }

    mutating func endTrack() throws {
        try Task.checkCancellation()
        if let unfinishedPacket { throw Failure.invalidEvent(track: track, index: unfinishedPacket) }
        if !ended { try write(tick, .endOfTrack) }
        let length = data.count - trackStart
        for i in 0..<4 { data[trackStart - 1 - i] = UInt8(truncatingIfNeeded: length >> (i * 8)) }
    }

    mutating func write(_ position: UInt64, _ message: MIDIFileDocument.Message) throws {
        try Task.checkCancellation()
        guard !ended, position >= tick, position - tick <= 0x0FFF_FFFF else { throw invalid }
        variableLength(Int(position - tick))
        tick = position
        switch message {
        case let .channel(c):
            guard unfinishedPacket == nil, c.channel < 16, c.data1 < 128, (c.data2 ?? 0) < 128,
                  c.kind.hasData2 == (c.data2 != nil) else { throw invalid }
            hasTransmission = true
            if c.status != runningStatus { data.append(c.status) }
            runningStatus = c.status
            data.append(c.data1)
            if let value = c.data2 { data.append(value) }
        case let .trackName(bytes): try meta(0x03, bytes)
        case let .instrumentName(bytes): try meta(0x04, bytes)
        case let .tempo(us):
            guard us <= 0xFF_FFFF else { throw invalid }
            try meta(0x51, Data([UInt8(us >> 16), UInt8(truncatingIfNeeded: us >> 8), UInt8(truncatingIfNeeded: us)]))
        case let .timeSignature(n, d, c, b): try meta(0x58, Data([n, d, c, b]))
        case let .keySignature(fifths, minor): try meta(0x59, Data([UInt8(bitPattern: fifths), minor ? 1 : 0]))
        case .endOfTrack: try meta(0x2F, Data())
        case let .meta(type, bytes): try meta(type, bytes)
        case let .systemExclusive(status, bytes):
            guard status == 0xF7 || (status == 0xF0 && unfinishedPacket == nil) else { throw invalid }
            hasTransmission = true
            let packet = status == 0xF0 || unfinishedPacket != nil
            unfinishedPacket = packet && bytes.last != 0xF7 ? index : nil
            data.append(status)
            try payload(bytes, packet: packet)
        }
        try requireSpace(0)
        index += 1
    }

    private mutating func meta(_ type: UInt8, _ bytes: Data) throws {
        guard type < 128 else { throw invalid }
        // Typed and raw messages share placement rules. Preserve any bytes after the defined prefix.
        let i = bytes.startIndex
        let tempoTrack = format != .simultaneousTracks || track == 0
        switch type {
        case 0x00:
            guard bytes.count >= 2, tick == 0, !hasTransmission, !hasSequenceNumber else { throw invalid }
            hasSequenceNumber = true
        case 0x03: guard tick == 0 else { throw invalid }
        case 0x20: guard !bytes.isEmpty, bytes[i] < 16 else { throw invalid }
        case 0x2F:
            guard unfinishedPacket == nil else { throw invalid }
            ended = true
        case 0x51: guard tempoTrack, bytes.count >= 3 else { throw invalid }
        case 0x54:
            guard tempoTrack, bytes.count >= 5, bytes[i] < 128, bytes[i] & 0x1F < 24 else { throw invalid }
            let rate = Int(bytes[i] >> 5)
            let minute = bytes[i + 1], second = bytes[i + 2], frame = bytes[i + 3]
            let frameCounts: [UInt8] = [24, 25, 30, 30]
            guard minute < 60, second < 60, frame < frameCounts[rate], bytes[i + 4] < 100 else { throw invalid }
            // Drop-frame timecode skips labels 00 and 01 at each minute except multiples of ten.
            if rate == 2, !minute.isMultiple(of: 10), second == 0, frame < 2 { throw invalid }
        case 0x58: guard bytes.count >= 4 else { throw invalid }
        case 0x59:
            guard bytes.count >= 2, (-7...7).contains(Int8(bitPattern: bytes[i])), bytes[i + 1] <= 1 else {
                throw invalid
            }
        case 0x7F:
            let idLength = bytes.first == 0 ? 3 : 1
            guard bytes.count >= idLength, bytes.prefix(idLength).allSatisfy({ $0 < 128 }) else { throw invalid }
        default: break
        }
        data.append(0xFF)
        data.append(type)
        try payload(bytes)
    }

    private mutating func payload(_ bytes: Data, packet: Bool = false) throws {
        runningStatus = nil
        guard bytes.count <= 0x0FFF_FFFF else { throw invalid }
        variableLength(bytes.count)
        try requireSpace(bytes.count)
        // A standalone F7 escape has no SysEx data restrictions.
        if packet {
            let body = unfinishedPacket == nil ? bytes.dropLast() : bytes
            for (offset, byte) in body.enumerated() {
                if offset.isMultiple(of: 16_384) { try Task.checkCancellation() }
                guard byte < 0x80 || byte >= 0xF8 else { throw invalid }
            }
        }
        var i = bytes.startIndex
        while i < bytes.endIndex {
            try Task.checkCancellation()
            let end = i + min(65_536, bytes.endIndex - i)
            data.append(bytes[i..<end])
            i = end
        }
    }

    private func requireSpace(_ extra: Int) throws {
        guard extra <= limit - data.count, extra <= Int(UInt32.max) - (data.count - trackStart) else {
            throw Failure.outputTooLarge
        }
    }

    private mutating func variableLength(_ value: Int) {
        for shift in [21, 14, 7] where value >> shift != 0 {
            data.append(UInt8((value >> shift) & 0x7F) | 0x80)
        }
        data.append(UInt8(value & 0x7F))
    }
}
