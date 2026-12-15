import Foundation
import MIDIFile
import Testing

@Test func beatAdapterRoundsAbsoluteTicksWithoutDrift() throws {
    let positions = [0.0, 0.1, 0.35, 0.49, 0.5, 0.51, 0.8, 1.2, 1.5, 2.5, 3.5, 4.5]
    let events = positions.enumerated().map { index, tick in
        MIDIFileChannelEvent(beat: tick / 3840, status: 0xB0, data1: 7, data2: UInt8(index))
    }
    let bytes = try MIDIFileEncoder().encode(ticksPerQuarter: 3840, quarterBPM: 60, tracks: [events])
    let file = try MIDIFileReader().read(bytes)
    #expect(file.tracks[1].dropLast().map(\.tick) == positions.map { UInt64($0.rounded()) })
}

@Test func beatAdapterChecksSingleByteMessagesAndRoundsTempoOnce() throws {
    let input = [MIDIFileChannelEvent(beat: 0, status: 0xC1, data1: 10),
                 MIDIFileChannelEvent(beat: 0, status: 0xD1, data1: 99)]
    let encoder = MIDIFileEncoder()
    let data = try encoder.encode(ticksPerQuarter: 480, quarterBPM: 60_000_000 / 499_999.5, tracks: [input])
    let result = try MIDIFileReader().read(data)
    #expect(result.tracks[0][0].message == .tempo(microsecondsPerQuarter: 500_000))
    #expect(result.tracks[1].map(\.message) == [
        .channel(.init(kind: .programChange, channel: 1, data1: 10)),
        .channel(.init(kind: .channelPressure, channel: 1, data1: 99)),
        .endOfTrack
    ])
    for event in input {
        let extra = MIDIFileChannelEvent(beat: 0, status: event.status, data1: event.data1, data2: 12)
        #expect(throws: MIDIFileEncodingError.invalidEvent(track: 1, index: 0)) {
            try encoder.encode(ticksPerQuarter: 480, quarterBPM: 60, tracks: [[], [extra]])
        }
    }
}

@Test func beatAdapterPreservesBothPedalOrdersAndLongIntegerTicks() throws {
    for tick in [480, 16_777_217] {
        let off = MIDIFileChannelEvent(beat: Double(tick), status: 0x80, data1: 60, data2: 64)
        let pedal = MIDIFileChannelEvent(beat: Double(tick), status: 0xB0, data1: 64, data2: 127)
        for pair in [[off, pedal], [pedal, off]] {
            let events = [MIDIFileChannelEvent(beat: 0, status: 0x90, data1: 60, data2: 100)] + pair
            let bytes = try MIDIFileEncoder().encode(ticksPerQuarter: 1, quarterBPM: 120, tracks: [events])
            let file = try MIDIFileReader().read(bytes)
            #expect(file.tracks[1].map(\.tick) == [0, UInt64(tick), UInt64(tick), UInt64(tick)])
            let status = file.tracks[1].compactMap { event -> UInt8? in
                if case let .channel(c) = event.message { return c.status }
                return nil
            }
            #expect(status == events.map(\.status))
        }
    }
}

private typealias Document = MIDIFileDocument
private typealias Event = MIDIFileEncoder.Event
private typealias Message = Document.Message
private typealias Failure = MIDIFileEncodingError

private func file(_ events: [Event]) throws -> Data {
    try MIDIFileEncoder().encode(format: .singleTrack, division: .ticksPerQuarter(480), tracks: [events])
}

private func event(_ tick: UInt64, _ message: Message) -> Event {
    Event(tick: tick, message: message)
}

private let on = Message.channel(.init(kind: .noteOn, channel: 15, data1: 60, data2: 100))
private let off = Message.channel(.init(kind: .noteOff, channel: 15, data1: 60, data2: 50))

@Test func exactWriterRetainsBothPedalOrdersAndTheTrailingRest() throws {
    let pedal = Message.channel(.init(kind: .controlChange, channel: 15, data1: 64, data2: 127))
    for releaseFirst in [true, false] {
        let track = [event(0, on), event(480, releaseFirst ? off : pedal),
                     event(480, releaseFirst ? pedal : off), event(960, .endOfTrack)]
        var expected: [UInt8] = [
            77, 84, 104, 100, 0, 0, 0, 6, 0, 0, 0, 1, 1, 224,
            77, 84, 114, 107, 0, 0, 0, 18, 0, 0x9F, 60, 100, 0x83, 0x60
        ]
        expected += releaseFirst ? [0x8F, 60, 50, 0, 0xBF, 64, 127] : [0xBF, 64, 127, 0, 0x8F, 60, 50]
        expected += [0x83, 0x60, 0xFF, 47, 0]
        let data = try file(track)
        #expect(data == Data(expected))
        let read = try MIDIFileReader().read(data)
        #expect(read.tracks[0].map(\.tick) == track.map(\.tick))
        #expect(read.tracks[0].map(\.message) == track.map(\.message))
    }
}

@Test func exactWriterHandlesAllDivisionsAndIndependentTrackEnds() throws {
    var divisions: [Document.Division] = [.ticksPerQuarter(1), .ticksPerQuarter(32_767)]
    for rate in Document.FrameRate.allCases {
        for resolution: UInt8 in [1, 255] { divisions.append(.smpte(rate: rate, ticksPerFrame: resolution)) }
    }
    let first = [event(0, .tempo(microsecondsPerQuarter: 500_000)), event(20, .tempo(microsecondsPerQuarter: 333_333)),
                 event(100, .endOfTrack)]
    let second = [event(5, on), event(5, on), event(10, off), event(10, off)]
    for division in divisions {
        for format: Document.Format in [.independentSequences, .simultaneousTracks] {
            let data = try MIDIFileEncoder().encode(format: format, division: division, tracks: [first, second, []])
            let doc = try MIDIFileReader().read(data)
            #expect(doc.format == format)
            #expect(doc.division == division)
            #expect(doc.tracks[0].map(\.message) == first.map(\.message))
            #expect(doc.tracks[1].map(\.message) == second.map(\.message) + [.endOfTrack])
            #expect(doc.tracks[2].map(\.message) == [.endOfTrack])
            #expect(doc.tracks.compactMap { $0.last?.tick } == [100, 10, 0])
        }
    }
}

@Test func exactWriterUsesShortestDeltaAndSupportsTicksBeyondUInt32() throws {
    let steps: [(UInt64, [UInt8])] = [
        (0, [0]), (127, [127]), (128, [129, 0]), (16_383, [255, 127]), (16_384, [129, 128, 0]),
        (2_097_151, [255, 255, 127]), (2_097_152, [129, 128, 128, 0]),
        (16_777_217, [136, 128, 128, 1]), (0x0FFF_FFFF, [255, 255, 255, 127])
    ]
    var tick: UInt64 = 0
    var events: [Event] = []
    var expected: [UInt8] = []
    for (delta, bytes) in steps + Array(repeating: steps.last!, count: 16) {
        tick += delta
        expected += bytes
        if events.isEmpty { expected.append(0x9F) }
        expected += [60, 100]
        events.append(event(tick, on))
    }
    let data = try file(events)
    #expect(Array(data.dropFirst(22)) == expected + [0, 255, 47, 0])
    #expect(tick > UInt32.max)
    let doc = try MIDIFileReader().read(data)
    #expect(doc.tracks[0].last?.tick == tick)
}

@Test func rawMetadataExtensionsAndSystemPacketsKeepTheirFullPayloads() throws {
    let bytes = Data([99, 3, 2, 24, 8, 254, 255]).dropFirst()
    let records: [Message] = [
        on, on, .meta(type: 0x58, data: bytes), on,
        .meta(type: 0x51, data: Data([0, 0, 0, 255])),
        .meta(type: 0x59, data: Data([249, 1, 128])),
        .systemExclusive(status: 0xF0, data: Data([125, 1, 248])),
        .meta(type: 0x70, data: Data([255, 0])),
        .systemExclusive(status: 0xF7, data: Data([2, 247])),
        .systemExclusive(status: 0xF7, data: Data([247, 128, 255])),
        on, .meta(type: 0x2F, data: Data([7]))
    ]
    let data = try file(records.map { event(0, $0) })
    let expected: [UInt8] = [
        0, 159, 60, 100, 0, 60, 100,
        0, 255, 88, 6, 3, 2, 24, 8, 254, 255, 0, 159, 60, 100,
        0, 255, 81, 4, 0, 0, 0, 255, 0, 255, 89, 3, 249, 1, 128,
        0, 240, 3, 125, 1, 248, 0, 255, 112, 2, 255, 0,
        0, 247, 2, 2, 247, 0, 247, 3, 247, 128, 255, 0, 159, 60, 100, 0, 255, 47, 1, 7
    ]
    #expect(Array(data.dropFirst(22)) == expected)
    #expect(try MIDIFileReader().read(data).tracks[0].count == records.count)
}

@Test func typedMetadataAndLongNamesRoundTripWithoutTextConversion() throws {
    let name = Data(repeating: 255, count: 65_537)
    let messages: [Message] = [
        .trackName(name), .instrumentName(Data([0, 128, 1])),
        .tempo(microsecondsPerQuarter: 0xFF_FFFF),
        .timeSignature(numerator: 7, denominatorPower: 3, clocksPerClick: 36, thirtySecondsPerQuarter: 8),
        .keySignature(fifths: -7, minor: true), .keySignature(fifths: 7, minor: false),
        .systemExclusive(status: 240, data: Data([125, 247])), .endOfTrack
    ]
    let data = try file(messages.map { event(0, $0) })
    #expect(Array(data[22..<28]) == [0, 255, 3, 132, 128, 1])
    let result = try MIDIFileReader().read(data)
    #expect(result.tracks[0].map(\.message) == messages)
}

@Test func invalidFormatOrderAndBoundsNeverReturnAPartialFile() throws {
    let encoder = MIDIFileEncoder()
    #expect(throws: Failure.invalidTrackCount) {
        try encoder.encode(format: .singleTrack, division: .ticksPerQuarter(480), tracks: [[], []])
    }
    for count in [0, 65_536] {
        #expect(throws: Failure.invalidTrackCount) {
            try encoder.encode(format: .simultaneousTracks, division: .ticksPerQuarter(480),
                               tracks: Array(repeating: [], count: count))
        }
    }
    for division: Document.Division in [.ticksPerQuarter(0), .ticksPerQuarter(32_768), .smpte(rate: .fps25, ticksPerFrame: 0)] {
        #expect(throws: Failure.invalidResolution) {
            try encoder.encode(format: .singleTrack, division: division, tracks: [[]])
        }
    }
    for bad in [[event(2, on), event(1, off)], [event(0, on), event(0x1000_0000, off)],
                [event(0, .endOfTrack), event(0, on)], [event(0, .endOfTrack), event(0, .endOfTrack)]] {
        #expect(throws: Failure.invalidEvent(track: 0, index: 1)) { try file(bad) }
    }
    let track = [event(0, .trackName(Data(repeating: 42, count: 128)))]
    let baseline = try file(track)
    for limit in [Int.min, 0, 25, baseline.count - 1] {
        #expect(throws: Failure.outputTooLarge) {
            try MIDIFileEncoder(maximumFileBytes: limit).encode(format: .singleTrack, division: .ticksPerQuarter(480), tracks: [track])
        }
    }
    let exact = try MIDIFileEncoder(maximumFileBytes: baseline.count).encode(
        format: .singleTrack, division: .ticksPerQuarter(480), tracks: [track])
    #expect(exact == baseline)
}

@Test func malformedMessagesAndUnclosedPacketsAreRejectedAtTheirSource() {
    let invalid: [Message] = [
        .channel(.init(kind: .noteOn, channel: 16, data1: 60, data2: 0)),
        .channel(.init(kind: .channelPressure, channel: 0, data1: 64, data2: 0)),
        .channel(.init(kind: .programChange, channel: 0, data1: 128)),
        .channel(.init(kind: .noteOff, channel: 0, data1: 60)),
        .channel(.init(kind: .pitchBend, channel: 0, data1: 0, data2: 128)),
        .tempo(microsecondsPerQuarter: 0x100_0000), .keySignature(fifths: 8, minor: false),
        .meta(type: 128, data: Data()), .meta(type: 81, data: Data([1, 2])),
        .meta(type: 88, data: Data([1, 2, 3])), .meta(type: 89, data: Data([0, 2])),
        .systemExclusive(status: 0xFA, data: Data()), .systemExclusive(status: 0xF0, data: Data([125])),
        .systemExclusive(status: 0xF0, data: Data([125, 247, 0, 247]))
    ]
    for value in invalid {
        #expect(throws: Failure.invalidEvent(track: 0, index: 0)) { try file([event(0, value)]) }
    }
    let packet = event(0, .systemExclusive(status: 240, data: Data([125])))
    for bad: Message in [on, .endOfTrack, packet.message, .systemExclusive(status: 247, data: Data([144, 247]))] {
        #expect(throws: Failure.invalidEvent(track: 0, index: 1)) { try file([packet, event(1, bad)]) }
    }
}

private func rawMeta(_ type: UInt8, _ bytes: [UInt8]) -> Message {
    .meta(type: type, data: Data([0xFF] + bytes).dropFirst())
}

@Test func metaPrefixesValidateOnlyDefinedBytes() throws {
    let malformed: [Message] = [
        rawMeta(0, []), rawMeta(0, [1]), rawMeta(0x20, []), rawMeta(0x20, [16]),
        rawMeta(0x7F, []), rawMeta(0x7F, [0]), rawMeta(0x7F, [0, 1]),
        rawMeta(0x7F, [128]), rawMeta(0x7F, [0, 128, 2]), rawMeta(0x7F, [0, 1, 128])
    ]
    for message in malformed {
        #expect(throws: Failure.invalidEvent(track: 0, index: 0)) { try file([event(0, message)]) }
    }
    let valid = [rawMeta(0, [255, 255, 128]), rawMeta(0x20, [15, 255]), rawMeta(0x7F, [0x7D, 255]),
                 rawMeta(0x7F, [0, 1, 2, 255]), rawMeta(0x70, [255])]
    let bytes = try file(valid.map { event(0, $0) })
    #expect(Array(bytes.dropFirst(22)) == [
        0, 255, 0, 3, 255, 255, 128, 0, 255, 32, 2, 15, 255, 0, 255, 127, 2, 125, 255,
        0, 255, 127, 4, 0, 1, 2, 255, 0, 255, 112, 1, 255, 0, 255, 47, 0
    ])
}

@Test func smpteOffsetUsesItsOwnFrameRateAndHundredths() throws {
    let invalid: [[UInt8]] = [
        [0, 0, 0, 0], [0x80, 0, 0, 0, 0], [24, 0, 0, 0, 0], [0, 60, 0, 0, 0], [0, 0, 60, 0, 0],
        [0, 0, 0, 0, 100], [0, 0, 0, 24, 0], [0x20, 0, 0, 25, 0], [0x40, 0, 0, 30, 0],
        [0x60, 0, 0, 30, 0], [0x40, 1, 0, 0, 0], [0x40, 59, 0, 1, 99]
    ]
    for bytes in invalid {
        #expect(throws: Failure.invalidEvent(track: 0, index: 0)) { try file([event(0, rawMeta(0x54, bytes))]) }
    }
    let valid: [[UInt8]] = [
        [23, 59, 59, 23, 99, 255], [0x37, 59, 59, 24, 99], [0x57, 59, 59, 29, 99],
        [0x77, 59, 59, 29, 99], [0x40, 10, 0, 0, 0], [0x40, 1, 0, 2, 0], [0x40, 1, 1, 0, 0],
        [0x60, 1, 0, 0, 0], [0x60, 59, 0, 1, 99]
    ]
    let tracks = valid.map { [event(0, rawMeta(0x54, $0))] }
    let data = try MIDIFileEncoder().encode(format: .independentSequences,
                                            division: .smpte(rate: .fps24, ticksPerFrame: 1), tracks: tracks)
    let result = try MIDIFileReader().read(data)
    #expect(result.tracks.map { $0[0].message } == tracks.map { $0[0].message })
}

@Test func sequenceAndTrackMetadataRespectTheirScope() throws {
    let sequence = rawMeta(0, [0, 1])
    for message in [sequence, .trackName(Data()), rawMeta(3, [65])] {
        #expect(throws: Failure.invalidEvent(track: 0, index: 0)) { try file([event(1, message)]) }
    }
    let prefix = rawMeta(0x20, [0])
    let preceding: [Message] = [
        sequence, on, .systemExclusive(status: 0xF0, data: Data([125, 247])),
        .systemExclusive(status: 0xF7, data: Data([0xF8]))
    ]
    for message in preceding {
        #expect(throws: Failure.invalidEvent(track: 0, index: 2)) {
            try file([event(0, message), event(0, prefix), event(0, sequence)])
        }
    }
    let tempo = Message.tempo(microsecondsPerQuarter: 0)
    let offset = rawMeta(0x54, [0, 0, 0, 0, 0])
    let writer = MIDIFileEncoder()
    for message in [sequence, tempo, rawMeta(0x51, [7, 161, 32]), offset] {
        #expect(throws: Failure.invalidEvent(track: 1, index: 1)) {
            try writer.encode(format: .simultaneousTracks, division: .ticksPerQuarter(480),
                              tracks: [[event(0, sequence)], [event(0, prefix), event(0, message)]])
        }
    }
    let track = [event(0, prefix), event(0, sequence), event(0, offset), event(0, tempo), event(0, on)]
    _ = try writer.encode(format: .independentSequences, division: .ticksPerQuarter(480), tracks: [track, track])
    let meter = rawMeta(0x58, [0, 2, 24, 8])
    _ = try writer.encode(format: .simultaneousTracks, division: .ticksPerQuarter(480),
                          tracks: [[event(0, on)], [event(0, sequence), event(0, meter)]])
}

@Test func implicitEndIdentifiesTheLastUnfinishedPacket() {
    let start = event(0, .systemExclusive(status: 0xF0, data: Data([125])))
    let more = event(0, .systemExclusive(status: 0xF7, data: Data([1])))
    let text = event(0, rawMeta(1, [65]))
    #expect(throws: Failure.invalidEvent(track: 0, index: 0)) { try file([start, text]) }
    #expect(throws: Failure.invalidEvent(track: 0, index: 2)) { try file([start, text, more, text]) }
}

@Test func cancellationDoesNotPoisonFollowingEncodes() async throws {
    let encoder = MIDIFileEncoder()
    let task = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        #expect(throws: CancellationError.self) {
            try encoder.encode(format: .singleTrack, division: .ticksPerQuarter(1), tracks: [[event(0, on)]])
        }
        #expect(throws: CancellationError.self) {
            try encoder.encode(ticksPerQuarter: 480, quarterBPM: 60, tracks: [[]])
        }
    }
    await task.value
    #expect(try encoder.encode(format: .singleTrack, division: .ticksPerQuarter(1), tracks: [[]]).count == 26)
}
