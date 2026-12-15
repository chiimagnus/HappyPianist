import Foundation

public enum MIDIFileReadingError: Error, Equatable, Sendable {
    case notRegularFile
    case fileTooLarge
    case tooManyTracks
    case tooManyEvents(offset: Int)
    case tickOutOfRange(offset: Int)
    case invalidHeader
    case unsupportedFormat(UInt16)
    case invalidDivision(UInt16)
    case trackCountMismatch
    case truncated(offset: Int)
    case invalidVariableLength(offset: Int)
    case invalidStatus(offset: Int)
    case invalidDataByte(offset: Int)
    case invalidMetaEvent(offset: Int)
    case invalidSystemExclusive(offset: Int)
    case missingEndOfTrack(track: Int)
    case bytesAfterEndOfTrack(offset: Int)
}

/// Synchronous, bounded SMF reading. Call from a worker task for large files.
public struct MIDIFileReader: Sendable {
    public struct Limits: Sendable {
        public var fileBytes = 64 * 1_024 * 1_024
        public var trackCount = 4_096
        /// Total across all tracks, including meta events and end-of-track.
        public var eventCount = 1_048_576
        public var lastTick = UInt64.max

        public init() {}
    }

    public let limits: Limits

    public init(limits: Limits = .init()) {
        self.limits = limits
    }

    public func read(from url: URL) throws -> MIDIFileDocument {
        try Task.checkCancellation()
        guard url.isFileURL, try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw MIDIFileReadingError.notRegularFile
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var bytes = Data()
        while true {
            try Task.checkCancellation()
            guard bytes.count <= limits.fileBytes else { throw MIDIFileReadingError.fileTooLarge }
            // Read at most one byte beyond the budget, even if the file grows while open.
            let count = min(65_535, limits.fileBytes - bytes.count) + 1
            guard let block = try handle.read(upToCount: count), !block.isEmpty else { break }
            bytes.append(block)
        }
        return try read(bytes)
    }

    public func read(_ bytes: Data) throws -> MIDIFileDocument {
        try Task.checkCancellation()
        guard bytes.count <= limits.fileBytes else { throw MIDIFileReadingError.fileTooLarge }
        // Data slices may have a nonzero startIndex. All offsets are relative to MThd.
        let source = bytes.startIndex == 0 ? bytes : Data(bytes)
        var parser = SMFParser(source: source, limits: limits, end: source.count)
        return try parser.parse()
    }
}

private struct SMFParser {
    typealias Document = MIDIFileDocument
    typealias Failure = MIDIFileReadingError

    let source: Data
    let limits: MIDIFileReader.Limits
    var end: Int
    var position = 0
    var eventCount = 0

    mutating func parse() throws -> Document {
        let header = try chunk()
        guard header.type == 0x4D54_6864, header.end - position >= 6 else { throw Failure.invalidHeader }
        let rawFormat = try word()
        guard let format = Document.Format(rawValue: rawFormat) else { throw Failure.unsupportedFormat(rawFormat) }
        let trackCount = Int(try word())
        guard trackCount > 0, format != .singleTrack || trackCount == 1 else { throw Failure.trackCountMismatch }
        guard trackCount <= limits.trackCount else { throw Failure.tooManyTracks }
        let division = try Self.division(word())
        position = header.end

        var tracks: [[Document.Event]] = []
        while position < source.count {
            try Task.checkCancellation()
            let next = try chunk()
            switch next.type {
            case 0x4D54_6864: // MThd
                throw Failure.invalidHeader
            case 0x4D54_726B: // MTrk
                guard tracks.count < trackCount else { throw Failure.trackCountMismatch }
                end = next.end
                tracks.append(try track(tracks.count))
                end = source.count
            default:
                // SMF readers skip unknown chunks by their declared length.
                position = next.end
            }
        }
        guard tracks.count == trackCount else { throw Failure.trackCountMismatch }
        return Document(bytes: source, format: format, division: division, tracks: tracks)
    }

    private static func division(_ raw: UInt16) throws -> Document.Division {
        if raw & 0x8000 == 0 {
            guard raw > 0 else { throw Failure.invalidDivision(raw) }
            return .ticksPerQuarter(raw)
        }
        let ticksPerFrame = UInt8(truncatingIfNeeded: raw)
        guard let rate = Document.FrameRate(rawValue: Int8(bitPattern: UInt8(raw >> 8))), ticksPerFrame > 0 else {
            throw Failure.invalidDivision(raw)
        }
        return .smpte(rate: rate, ticksPerFrame: ticksPerFrame)
    }

    private mutating func chunk() throws -> (type: UInt32, end: Int) {
        let type = try UInt32(word()) << 16 | UInt32(word())
        let length = try Int(word()) << 16 | Int(word())
        guard length <= end - position else { throw Failure.truncated(offset: position) }
        return (type, position + length)
    }

    private mutating func track(_ index: Int) throws -> [Document.Event] {
        var events: [Document.Event] = []
        var tick: UInt64 = 0
        var runningStatus: UInt8?
        var inSystemExclusive = false
        while position < end {
            try Task.checkCancellation()
            guard eventCount < limits.eventCount else { throw Failure.tooManyEvents(offset: position) }
            let start = position
            let delta = try variableLength()
            guard UInt64(delta) <= limits.lastTick - tick else { throw Failure.tickOutOfRange(offset: start) }
            tick += UInt64(delta)
            let offset = position
            let first = try byte()
            let message: Document.Message
            switch first {
            case 0xFF:
                runningStatus = nil
                message = try metaEvent(offset: offset)
            case 0xF0, 0xF7:
                runningStatus = nil
                guard !inSystemExclusive || first == 0xF7 else { throw Failure.invalidSystemExclusive(offset: offset) }
                let data = try payload()
                if first == 0xF0 || inSystemExclusive {
                    inSystemExclusive = data.last != 0xF7
                    // Only a terminal EOX and interleaved real-time bytes may set bit 7.
                    // A standalone F7 escape can contain arbitrary bytes.
                    let body = inSystemExclusive ? data : data.dropLast()
                    for (index, byte) in body.enumerated() {
                        if index.isMultiple(of: 16_384) { try Task.checkCancellation() }
                        guard byte < 0x80 || byte >= 0xF8 else {
                            throw Failure.invalidSystemExclusive(offset: offset)
                        }
                    }
                }
                message = .systemExclusive(status: first, data: data)
            default:
                guard !inSystemExclusive else { throw Failure.invalidSystemExclusive(offset: offset) }
                if first >= 0x80 { runningStatus = first }
                guard let status = runningStatus, let kind = Document.ChannelMessage.Kind(rawValue: status & 0xF0) else {
                    throw Failure.invalidStatus(offset: offset)
                }
                let data1 = first < 0x80 ? first : try dataByte()
                let data2 = kind == .programChange || kind == .channelPressure ? nil : try dataByte()
                message = .channel(.init(kind: kind, channel: status & 0x0F, data1: data1, data2: data2))
            }
            events.append(.init(id: .init(track: index, index: events.count), deltaTicks: delta,
                                tick: tick, byteRange: start..<position, message: message))
            eventCount += 1
            if case .endOfTrack = message {
                guard !inSystemExclusive else { throw Failure.invalidSystemExclusive(offset: offset) }
                guard position == end else { throw Failure.bytesAfterEndOfTrack(offset: position) }
                return events
            }
        }
        throw Failure.missingEndOfTrack(track: index)
    }

    private mutating func metaEvent(offset: Int) throws -> Document.Message {
        let type = try dataByte()
        let data = try payload()
        // RP-001 allows future extensions to known events. Consume the complete
        // declared payload but interpret only the fields the format defines today.
        let invalid = Failure.invalidMetaEvent(offset: offset)
        let i = data.startIndex
        switch type {
        case 0x03: return .trackName(data)
        case 0x04: return .instrumentName(data)
        case 0x2F: return .endOfTrack
        case 0x51:
            guard data.count >= 3 else { throw invalid }
            let tempo = UInt32(data[i]) << 16 | UInt32(data[i + 1]) << 8 | UInt32(data[i + 2])
            return .tempo(microsecondsPerQuarter: tempo)
        case 0x58:
            guard data.count >= 4 else { throw invalid }
            return .timeSignature(numerator: data[i], denominatorPower: data[i + 1],
                                  clocksPerClick: data[i + 2], thirtySecondsPerQuarter: data[i + 3])
        case 0x59:
            guard data.count >= 2 else { throw invalid }
            let fifths = Int8(bitPattern: data[i])
            guard (-7...7).contains(fifths), data[i + 1] <= 1 else { throw invalid }
            return .keySignature(fifths: fifths, minor: data[i + 1] == 1)
        default:
            return .meta(type: type, data: data)
        }
    }

    private mutating func payload() throws -> Data {
        let count = Int(try variableLength())
        guard count <= end - position else { throw Failure.truncated(offset: position) }
        defer { position += count }
        return source[position..<(position + count)]
    }

    private mutating func variableLength() throws -> UInt32 {
        let offset = position
        var value: UInt32 = 0
        for index in 0..<4 {
            let next = try byte()
            if index == 0, next == 0x80 { throw Failure.invalidVariableLength(offset: offset) }
            value = (value << 7) | UInt32(next & 0x7F)
            if next < 0x80 { return value }
        }
        throw Failure.invalidVariableLength(offset: offset)
    }

    private mutating func dataByte() throws -> UInt8 {
        let value = try byte()
        guard value < 0x80 else { throw Failure.invalidDataByte(offset: position - 1) }
        return value
    }

    private mutating func word() throws -> UInt16 {
        try UInt16(byte()) << 8 | UInt16(byte())
    }

    private mutating func byte() throws -> UInt8 {
        guard position < end else { throw Failure.truncated(offset: position) }
        defer { position += 1 }
        return source[position]
    }
}
