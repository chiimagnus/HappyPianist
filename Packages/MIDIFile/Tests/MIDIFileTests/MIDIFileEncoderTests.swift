import Foundation
import MIDIFile
import Testing

@Test func channelMessagesRetainTrackTimeAndSimultaneousOrder() throws {
    let track: [MIDIFileChannelEvent] = [
        .init(beat: 0, status: 0xC3, data1: 5),
        .init(beat: 0, status: 0x93, data1: 60, data2: 96),
        .init(beat: 0.5, status: 0x83, data1: 60),
        .init(beat: 0.5, status: 0xB3, data1: 64, data2: 54),
        .init(beat: 0.5, status: 0xB3, data1: 64, data2: 0),
        .init(beat: 0.5, status: 0xE3, data1: 0, data2: 64),
        .init(beat: 0.5, status: 0xD3, data1: 47),
        .init(beat: 0.5, status: 0xA3, data1: 62, data2: 12),
        .init(beat: 0.5, status: 0x93, data1: 62, data2: 100),
        .init(beat: 1, status: 0x83, data1: 62),
    ]
    let other: [MIDIFileChannelEvent] = [
        .init(beat: 0.25, status: 0x97, data1: 36, data2: 64),
        .init(beat: 1, status: 0x87, data1: 36),
    ]
    let data = try MIDIFileEncoder().encode(ticksPerQuarter: 480, quarterBPM: 120, tracks: [track, other])
    let smf = try TestSMF(data)
    #expect(smf.format == 1)
    #expect(smf.division == 480)
    #expect(smf.tempos == [500_000])
    #expect(smf.tracks.filter { !$0.isEmpty } == [track, other].map { events in
        events.map { event in
            TestSMF.Event(
                tick: Int(event.beat * 480),
                status: event.status,
                data: [event.data1] + ([0xC0, 0xD0].contains(event.status & 0xF0) ? [] : [event.data2])
            )
        }
    })
}

@Test func explicitResolutionAndConstantTempoAreIndependent() throws {
    let data = try MIDIFileEncoder().encode(
        ticksPerQuarter: 3840, quarterBPM: 60,
        tracks: [[.init(beat: 1.5, status: 0x90, data1: 127, data2: 127),
                  .init(beat: 2, status: 0x80, data1: 127)]]
    )
    let smf = try TestSMF(data)
    #expect(smf.division == 3840)
    #expect(smf.tempos == [1_000_000])
    #expect(smf.tracks.flatMap { $0 }.map(\.tick) == [5760, 7680])
    let empty = try TestSMF(MIDIFileEncoder().encode(ticksPerQuarter: 480, quarterBPM: 60, tracks: [[]]))
    #expect(empty.tracks.flatMap { $0 }.isEmpty)
}

@Test(arguments: [0, -1, 32_768])
func rejectsInvalidResolution(resolution: Int) {
    #expect(throws: MIDIFileEncodingError.invalidResolution) {
        try MIDIFileEncoder().encode(ticksPerQuarter: resolution, quarterBPM: 60, tracks: [[]])
    }
}

@Test(arguments: [0.0, -60, Double.nan, Double.infinity, 0.001, 100_000_000])
func rejectsUnrepresentableTempo(tempo: Double) {
    #expect(throws: MIDIFileEncodingError.invalidTempo) {
        try MIDIFileEncoder().encode(ticksPerQuarter: 480, quarterBPM: tempo, tracks: [[]])
    }
}

@Test func rejectsInvalidChannelEventsBeforeNativeEncoding() {
    let invalid: [MIDIFileChannelEvent] = [
        .init(beat: -1, status: 0x90, data1: 60),
        .init(beat: .nan, status: 0x90, data1: 60),
        .init(beat: .infinity, status: 0x90, data1: 60),
        .init(beat: 600_000, status: 0x90, data1: 60),
        .init(beat: 0, status: 0x70, data1: 60),
        .init(beat: 0, status: 0xF0, data1: 60),
        .init(beat: 0, status: 0x90, data1: 128),
        .init(beat: 0, status: 0x90, data1: 60, data2: 255),
    ]
    for event in invalid {
        #expect(throws: MIDIFileEncodingError.invalidEvent(track: 0, index: 0)) {
            try MIDIFileEncoder().encode(ticksPerQuarter: 480, quarterBPM: 60, tracks: [[event]])
        }
    }
    #expect(throws: MIDIFileEncodingError.invalidEvent(track: 0, index: 1)) {
        try MIDIFileEncoder().encode(ticksPerQuarter: 480, quarterBPM: 60, tracks: [[
            .init(beat: 2, status: 0x90, data1: 60, data2: 96),
            .init(beat: 1, status: 0x80, data1: 60),
        ]])
    }
    #expect(throws: MIDIFileEncodingError.invalidTrackCount) {
        try MIDIFileEncoder().encode(ticksPerQuarter: 480, quarterBPM: 60, tracks: [])
    }
}

// A test-only byte-level oracle for the writer's supported subset. It does not
// invoke AudioToolbox to decode or implement the future public SMF reader.
private struct TestSMF {
    struct Event: Equatable {
        let tick: Int
        let status: UInt8
        let data: [UInt8]
    }
    let format: Int
    let division: Int
    let tracks: [[Event]]
    let tempos: [Int]

    init(_ data: Data) throws {
        var file = Cursor(bytes: Array(data))
        try #require(file.take(4) == Array("MThd".utf8))
        let headerLength = try file.integer(4)
        try #require(headerLength >= 6)
        format = try file.integer(2)
        let count = try file.integer(2)
        division = try file.integer(2)
        _ = try file.take(headerLength - 6)
        var decoded: [[Event]] = []
        var tempoValues: [Int] = []
        for _ in 0..<count {
            try #require(file.take(4) == Array("MTrk".utf8))
            let length = try file.integer(4)
            var track = Cursor(bytes: try file.take(length))
            var events: [Event] = []
            var tick = 0
            var runningStatus: UInt8?
            var sawEnd = false
            while !track.atEnd {
                tick += try track.variableLength()
                let first = try track.byte()
                if first == 0xFF {
                    let type = try track.byte()
                    let length = try track.variableLength()
                    let value = try track.take(length)
                    if type == 0x51 {
                        try #require(value.count == 3)
                        tempoValues.append(value.reduce(0) { ($0 << 8) | Int($1) })
                    } else if type == 0x2F {
                        try #require(value.isEmpty)
                        sawEnd = true
                    }
                    runningStatus = nil
                    continue
                }
                let status: UInt8
                let data1: UInt8
                if first >= 0x80 {
                    status = first
                    runningStatus = status
                    data1 = try track.byte()
                } else {
                    status = try #require(runningStatus)
                    data1 = first
                }
                try #require((0x80...0xEF).contains(status))
                let kind = status & 0xF0
                let data2: [UInt8] = if kind == 0xC0 || kind == 0xD0 { [] } else { [try track.byte()] }
                try #require(data1 < 128 && data2.allSatisfy { $0 < 128 })
                events.append(.init(tick: tick, status: status, data: [data1] + data2))
            }
            try #require(sawEnd)
            decoded.append(events)
        }
        try #require(file.atEnd)
        tracks = decoded
        tempos = tempoValues
    }

    private struct Cursor {
        let bytes: [UInt8]
        var offset = 0
        var atEnd: Bool { offset == bytes.count }

        mutating func byte() throws -> UInt8 {
            try #require(offset < bytes.count)
            defer { offset += 1 }
            return bytes[offset]
        }

        mutating func take(_ count: Int) throws -> [UInt8] {
            try #require(count >= 0 && count <= bytes.count - offset)
            defer { offset += count }
            return Array(bytes[offset..<(offset + count)])
        }

        mutating func integer(_ count: Int) throws -> Int {
            try take(count).reduce(0) { ($0 << 8) | Int($1) }
        }

        mutating func variableLength() throws -> Int {
            var value = 0
            for _ in 0..<4 {
                let b = try byte()
                value = (value << 7) | Int(b & 0x7F)
                if b & 0x80 == 0 { return value }
            }
            throw TestSMFError.invalidVLQ
        }
    }
}

private enum TestSMFError: Error {
    case invalidVLQ
}
