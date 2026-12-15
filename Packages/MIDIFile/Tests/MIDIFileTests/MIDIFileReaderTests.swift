import Foundation
import MIDIFile
import Testing

private typealias Document = MIDIFileDocument
private typealias Failure = MIDIFileReadingError
private let eot: [UInt8] = [0, 0xFF, 0x2F, 0]
private let reader = MIDIFileReader()

private func word(_ n: Int) -> [UInt8] {
    [UInt8(truncatingIfNeeded: n >> 8), UInt8(truncatingIfNeeded: n)]
}

private func chunk(_ type: String, _ bytes: [UInt8]) -> [UInt8] {
    Array(type.utf8) + word(bytes.count >> 16) + word(bytes.count) + bytes
}

private func smf(
    _ tracks: [[UInt8]], format: Int = 0, division: Int = 480,
    declaredTracks: Int? = nil, headerExtra: [UInt8] = [], beforeTracks: [UInt8] = []
) -> Data {
    let header = word(format) + word(declaredTracks ?? tracks.count) + word(division) + headerExtra
    return Data(chunk("MThd", header) + beforeTracks + tracks.flatMap { chunk("MTrk", $0) })
}

struct MIDIFileReaderTests {
    @Test func retainsSourceBytesTrackIdentityAndOrderWithoutPairingNotes() throws {
        let on: [UInt8] = [0, 0x93, 60, 100]
        let repeated: [UInt8] = [127, 60, 86]
        let zeroVelocity: [UInt8] = [0x82, 0x61, 60, 0]
        let off: [UInt8] = [0, 0x83, 60, 7]
        let pedal: [UInt8] = [0, 0xB3, 64, 127]
        let orphan: [UInt8] = [0, 0x83, 65, 22]
        let base = [on, repeated, zeroVelocity]
        let events = [base + [off, pedal, orphan, on, eot], base + [pedal, off, orphan, on, eot]]
        let source = smf(events.map { $0.flatMap { $0 } }, format: 1)
        let input = (Data([42, 42]) + source).dropFirst(2)
        #expect(input.startIndex == 2)
        let file = try reader.read(input)
        #expect(file.bytes == source)
        #expect(file.format == .simultaneousTracks)
        #expect(file.division == .ticksPerQuarter(480))
        #expect(file.tracks.count == 2)
        for (trackIndex, track) in file.tracks.enumerated() {
            #expect(track.map(\.tick) == [0, 127, 480, 480, 480, 480, 480, 480])
            #expect(track.map(\.deltaTicks) == [0, 127, 353, 0, 0, 0, 0, 0])
            for (index, event) in track.enumerated() {
                #expect(event.id.track == trackIndex)
                #expect(event.id.index == index)
                #expect(Array(file.bytes[event.byteRange]) == events[trackIndex][index])
            }
            let messages = track.compactMap { if case let .channel(value) = $0.message { value } else { nil } }
            #expect(messages.map(\.channel) == Array(repeating: 3, count: 7))
            #expect(messages.map(\.kind) == [
                .noteOn, .noteOn, .noteOn, trackIndex == 0 ? .noteOff : .controlChange,
                trackIndex == 0 ? .controlChange : .noteOff, .noteOff, .noteOn,
            ])
            #expect(messages.filter(\.isNoteRelease).map(\.data2) == [0, 7, 22])
            #expect(track.last?.message == .endOfTrack)
        }
    }

    @Test func allChannelMessagesAndRunningStatus() throws {
        var bytes: [UInt8] = []
        var expected: [[UInt8]] = []
        for status in UInt8(0x80)...0xEF {
            let short = (0xC0...0xDF).contains(status)
            for value: UInt8 in [0, 127] {
                let data: [UInt8] = short ? [value] : [value, 127 - value]
                bytes += value == 0 ? [0, status] + data : [1] + data
                expected.append([status] + data)
            }
        }
        let channels = try reader.read(smf([bytes + eot])).tracks[0].compactMap { event -> [UInt8]? in
            guard case let .channel(message) = event.message else { return nil }
            return [message.status, message.data1] + (message.data2.map { [$0] } ?? [])
        }
        #expect(channels == expected)
    }

    @Test func interpretsTempoMeterKeyAndPreservesNonPianoMetadata() throws {
        let track: [UInt8] = [
            0, 0xFF, 3, 3, 0x41, 0x80, 0,
            0, 0xFF, 4, 5, 70, 108, 117, 116, 101,
            0, 0xC9, 73,
            0, 0xB9, 7, 0, 0, 64, 127, 0, 66, 80, 0, 67, 30,
            1, 0xFF, 0x51, 3, 7, 0xA1, 0x20,
            0, 0xFF, 0x58, 4, 6, 3, 36, 8,
            0, 0xFF, 0x59, 2, 0xF9, 1,
            5, 0xFF, 0x51, 4, 0x0F, 0x42, 0x40, 0xFF,
            0, 0xFF, 0x58, 6, 5, 2, 24, 8, 0xAC, 0xFF,
            0, 0xFF, 0x59, 3, 7, 0, 0x80,
            0, 0xFF, 0x70, 3, 0x01, 0x80, 0xFF,
        ]
        let source = smf([track + eot], headerExtra: [0xFF], beforeTracks: chunk("JUNK", [0, 1]))
        let file = try reader.read(source + Data(chunk("Xtra", [9])))
        #expect(file.bytes == source + Data(chunk("Xtra", [9])))
        let messages = file.tracks[0].map(\.message)
        #expect(messages[0] == .trackName(Data([0x41, 0x80, 0])))
        #expect(messages[1] == .instrumentName(Data("Flute".utf8)))
        let channel = messages.compactMap { if case let .channel(message) = $0 { message } else { nil } }
        #expect(channel.map(\.kind) == [.programChange] + Array(repeating: .controlChange, count: 4))
        #expect(channel.map(\.data1) == [73, 7, 64, 66, 67])
        #expect(channel.map(\.data2) == [nil, 0, 127, 80, 30])
        #expect(file.tracks[0].map(\.tick) == Array(repeating: 0, count: 7) + [1, 1, 1, 6, 6, 6, 6, 6])
        #expect(Array(messages.suffix(8)) == [
            .tempo(microsecondsPerQuarter: 500_000),
            .timeSignature(numerator: 6, denominatorPower: 3, clocksPerClick: 36, thirtySecondsPerQuarter: 8),
            .keySignature(fifths: -7, minor: true),
            .tempo(microsecondsPerQuarter: 1_000_000),
            .timeSignature(numerator: 5, denominatorPower: 2, clocksPerClick: 24, thirtySecondsPerQuarter: 8),
            .keySignature(fifths: 7, minor: false),
            .meta(type: 0x70, data: Data([1, 128, 255])),
            .endOfTrack,
        ])
    }

    @Test func separatedSysExPacketsAndEscapedSystemBytes() throws {
        let bytes: [UInt8] = [
            0, 0xF0, 3, 0x7D, 1, 0xF7,
            0, 0xF0, 2, 0x7D, 2,
            1, 0xF7, 1, 3,
            2, 0xF7, 2, 4, 0xF7,
            0, 0xF7, 2, 0xF8, 0xFA,
        ]
        let events = try reader.read(smf([bytes + eot])).tracks[0]
        #expect(events.map(\.tick) == [0, 0, 1, 3, 3, 3])
        let expected: [Document.Message] = [
            .systemExclusive(status: 0xF0, data: Data([0x7D, 1, 0xF7])),
            .systemExclusive(status: 0xF0, data: Data([0x7D, 2])),
            .systemExclusive(status: 0xF7, data: Data([3])),
            .systemExclusive(status: 0xF7, data: Data([4, 0xF7])),
            .systemExclusive(status: 0xF7, data: Data([0xF8, 0xFA])),
            .endOfTrack,
        ]
        #expect(events.map(\.message) == expected)
    }

    @Test func rejectsOverlongVariableLengthEncodingsInAllPositions() {
        for prefix: [UInt8] in [[], [0, 0xFF, 1], [0, 0xF0], [0, 0xF7]] {
            for suffix: [UInt8] in [[0], [1], [0x81, 0], [0xFF, 0xFF, 127]] {
                let malformed = prefix + [0x80] + suffix
                #expect(throws: Failure.invalidVariableLength(offset: 22 + prefix.count)) {
                    try reader.read(smf([malformed + eot]))
                }
            }
        }
    }

    @Test func validatesSysExPacketsWithoutInterpretingEscapesOrRealtimeBytes() throws {
        let split: [UInt8] = [0, 0xF0, 1, 0x7D]
        for status in UInt8(0x80)...0xF7 {
            let packet: [UInt8] = [0, 0xF0, 4, 0x7D, status, 1, 0xF7]
            #expect(throws: Failure.invalidSystemExclusive(offset: 23)) { try reader.read(smf([packet + eot])) }
            let continuation: [UInt8] = [0, 0xF7, 3, status, 1, 0xF7]
            #expect(throws: Failure.invalidSystemExclusive(offset: 27)) {
                try reader.read(smf([split + continuation + eot]))
            }
        }
        let valid: [UInt8] = split + [
            0, 0xFF, 1, 1, 65,
            1, 0xF7, 4, 2, 0xF8, 3, 0xF7,
            0, 0xF7, 4, 0xF7, 0x80, 0xFE, 0xFF,
        ]
        let events = try reader.read(smf([valid + eot])).tracks[0]
        #expect(events[2].message == .systemExclusive(status: 0xF7, data: Data([2, 0xF8, 3, 0xF7])))
        #expect(events[3].message == .systemExclusive(status: 0xF7, data: Data([0xF7, 0x80, 0xFE, 0xFF])))
    }

    @Test func keepsZeroTempoAndNumeratorForTimelineValidation() throws {
        let bytes: [UInt8] = [0, 0xFF, 0x51, 3, 0, 0, 0, 0, 0xFF, 0x58, 4, 0, 2, 24, 8]
        let track = try reader.read(smf([bytes + eot])).tracks[0]
        #expect(track[0].message == .tempo(microsecondsPerQuarter: 0))
        #expect(track[1].message == .timeSignature(numerator: 0, denominatorPower: 2,
                                                  clocksPerClick: 24, thirtySecondsPerQuarter: 8))
    }

    @Test func independentSequencesUseFullSMPTEFrameResolution() throws {
        let tracks: [[UInt8]] = [[0x81, 0x48, 0x90, 60, 1] + eot, eot]
        for rate in Document.FrameRate.allCases {
            for ticks in UInt8(1)...255 {
                let division = Int(UInt8(bitPattern: rate.rawValue)) << 8 | Int(ticks)
                let file = try reader.read(smf(tracks, format: 2, division: division))
                #expect(file.format == .independentSequences)
                #expect(file.division == .smpte(rate: rate, ticksPerFrame: ticks))
                #expect(file.tracks.map { $0.last?.tick } == [200, 0])
            }
            let actual = rate.framesPerSecond
            #expect(actual.numerator == (rate == .dropFrame ? 30_000 : UInt64(-rate.rawValue)))
            #expect(actual.denominator == (rate == .dropFrame ? 1_001 : 1))
        }
    }

    @Test func preservesVLQBoundariesAndLongDurations() throws {
        let deltas: [[UInt8]] = [
            [0], [127], [0x81, 0], [0xFF, 127], [0x81, 0x80, 0], [0xFF, 0xFF, 127],
            [0x81, 0x80, 0x80, 0], [0x88, 0x80, 0x80, 1],
        ] + Array(repeating: [0xFF, 0xFF, 0xFF, 127], count: 17)
        let data = deltas.flatMap { $0 + [0xC0, 42] } + eot
        let expected: [UInt32] = [0, 127, 128, 16_383, 16_384, 2_097_151, 2_097_152, 16_777_217]
            + Array(repeating: 0x0FFF_FFFF, count: 17) + [0]
        for division in [1, 997, 32_767] {
            let file = try reader.read(smf([data], division: division))
            #expect(file.format == .singleTrack)
            #expect(file.division == .ticksPerQuarter(UInt16(division)))
            #expect(file.tracks[0].map(\.deltaTicks) == expected)
            #expect(file.tracks[0].last?.tick == expected.reduce(0) { $0 + UInt64($1) })
        }
    }

    @Test func rejectsInvalidChunksAndTruncationInsteadOfReadingIntoNextTrack() throws {
        let good = smf([[0, 0x90, 60, 127] + eot, eot], format: 1)
        for count in 0..<good.count {
            #expect(throws: Failure.self) { try reader.read(good.prefix(count)) }
        }
        #expect(throws: Failure.invalidHeader) { try reader.read(Data(chunk("MThd", [0, 1]))) }
        #expect(throws: Failure.invalidHeader) { try reader.read(good + good) }
        #expect(throws: Failure.unsupportedFormat(3)) { try reader.read(smf([eot], format: 3)) }
        for file in [smf([]), smf([eot, eot]), smf([eot], format: 1, declaredTracks: 2), smf([eot, eot], declaredTracks: 1)] {
            #expect(throws: Failure.trackCountMismatch) { try reader.read(file) }
        }
        for raw in [0, 0x8001, 0xFF01, 0xE800, 0xE700, 0xE300, 0xE200] {
            #expect(throws: Failure.invalidDivision(UInt16(raw))) { try reader.read(smf([eot], division: raw)) }
        }
        var oversized = good
        oversized.replaceSubrange(18..<22, with: [255, 255, 255, 255])
        #expect(throws: Failure.truncated(offset: 22)) { try reader.read(oversized) }
        for partial: [UInt8] in [[0], [0, 0x90, 60], [0, 0xFF, 3, 2, 1], [0, 0xF0, 2], [0x80]] {
            #expect(throws: Failure.self) { try reader.read(smf([partial, eot], format: 1)) }
        }
        #expect(throws: Failure.missingEndOfTrack(track: 0)) { try reader.read(smf([[0, 0xC0, 3]])) }
        #expect(throws: Failure.bytesAfterEndOfTrack(offset: 26)) { try reader.read(smf([eot + eot])) }
    }

    @Test func rejectsInvalidEventsAndRunningStatusAcrossBoundaries() throws {
        let longVLQ: [UInt8] = [0xFF, 0xFF, 0xFF, 0xFF, 0]
        #expect(throws: Failure.invalidVariableLength(offset: 22)) { try reader.read(smf([longVLQ + eot])) }
        #expect(throws: Failure.invalidVariableLength(offset: 25)) { try reader.read(smf([[0, 0xFF, 3] + longVLQ + eot])) }
        for first in UInt8(0xF1)...0xFE where first != 0xF7 {
            #expect(throws: Failure.invalidStatus(offset: 23)) { try reader.read(smf([[0, first] + eot])) }
        }
        for bytes: [UInt8] in [[0, 0x90, 128, 30], [0, 0x90, 30, 128], [0, 0xFF, 128, 0]] {
            #expect(throws: Failure.self) { try reader.read(smf([bytes + eot])) }
        }
        for meta: [UInt8] in [[0x51, 2, 1, 2], [0x58, 0],
                              [0x59, 1, 1], [0x59, 2, 8, 1], [0x59, 2, 0xF8, 0], [0x59, 2, 0, 2]] {
            #expect(throws: Failure.invalidMetaEvent(offset: 23)) { try reader.read(smf([[0, 0xFF] + meta + eot])) }
        }
        let on: [UInt8] = [0, 0x90, 50, 80]
        let running: [UInt8] = [0, 51, 80]
        for barrier: [UInt8] in [[0, 0xFF, 1, 0], [0, 0xF0, 1, 0xF7], [0, 0xF7, 0]] {
            let input = smf([on + barrier + running + eot])
            #expect(throws: Failure.invalidStatus(offset: 27 + barrier.count)) { try reader.read(input) }
        }
        #expect(throws: Failure.invalidStatus(offset: 39)) { try reader.read(smf([on + eot, running + eot], format: 1)) }
        for bytes: [UInt8] in [eot, on + eot, [0, 0xF0, 1, 0xF7] + eot] {
            #expect(throws: Failure.invalidSystemExclusive(offset: 27)) {
                try reader.read(smf([[0, 0xF0, 1, 0x7D] + bytes]))
            }
        }
    }

    @Test func budgetsAreInclusiveAndApplyAcrossTracks() throws {
        let bytes = smf([[1, 0xC0, 2] + eot, eot], format: 1)
        var limits = MIDIFileReader.Limits()
        limits.fileBytes = bytes.count
        limits.trackCount = 2
        limits.eventCount = 3
        limits.lastTick = 1
        #expect(try MIDIFileReader(limits: limits).read(bytes).tracks.count == 2)
        limits.lastTick = 0
        #expect(throws: Failure.tickOutOfRange(offset: 22)) { try MIDIFileReader(limits: limits).read(bytes) }
        limits.eventCount = 2
        limits.lastTick = .max
        #expect(throws: Failure.tooManyEvents(offset: 37)) { try MIDIFileReader(limits: limits).read(bytes) }
        limits.trackCount = 1
        #expect(throws: Failure.tooManyTracks) { try MIDIFileReader(limits: limits).read(bytes) }
        limits.fileBytes -= 1
        #expect(throws: Failure.fileTooLarge) { try MIDIFileReader(limits: limits).read(bytes) }
    }

    @Test func readsUnicodeURLsInBlocksAndRespondsToTaskCancellation() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("双手 🎵.mid")
        let bytes = smf([[0, 0xFF, 1, 0x84, 0x80, 0] + Array(repeating: 32, count: 65_536) + eot])
        try bytes.write(to: file)
        var limits = MIDIFileReader.Limits()
        limits.fileBytes = bytes.count
        #expect(try MIDIFileReader(limits: limits).read(from: file).bytes == bytes)
        limits.fileBytes -= 1
        #expect(throws: Failure.fileTooLarge) { try MIDIFileReader(limits: limits).read(from: file) }
        #expect(throws: Failure.notRegularFile) { try reader.read(from: folder) }
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            #expect(throws: CancellationError.self) { try reader.read(from: file) }
            #expect(throws: CancellationError.self) { try reader.read(bytes) }
        }
        await task.value
        #expect(try reader.read(from: file).tracks[0].count == 2)
    }

    @Test func acceptsThePublicChannelEventEncoderOutput() throws {
        let bytes = try MIDIFileEncoder().encode(ticksPerQuarter: 480, quarterBPM: 120, tracks: [[
            .init(beat: 1, status: 0x90, data1: 60, data2: 96),
            .init(beat: 2, status: 0x80, data1: 60, data2: 56),
        ]])
        let file = try reader.read(bytes)
        #expect(file.bytes == bytes)
        #expect(file.division == .ticksPerQuarter(480))
        #expect(file.tracks[0].contains { $0.message == .tempo(microsecondsPerQuarter: 500_000) })
        let notes = file.tracks[1].filter { if case .channel = $0.message { true } else { false } }
        #expect(notes.map(\.tick) == [480, 960])
    }
}
