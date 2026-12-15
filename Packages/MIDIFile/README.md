# MIDIFile

Read and write Standard MIDI Files (SMF) in Swift.
The package has no package dependencies and requires no MIDI device.

## Read a file

```swift
import Foundation
import MIDIFile

func inspect(_ url: URL) throws {
    let file = try MIDIFileReader().read(from: url)
    for track in file.tracks {
        for event in track {
            if case let .channel(message) = event.message, message.isNoteRelease {
                print(event.id.track, event.id.index, event.tick, message.channel, message.data1)
            }
        }
    }
}
```

Use `read(_ data: Data)` for an in-memory source. Both methods are synchronous.
Run them off the main actor. A cancelled task throws `CancellationError`.
I/O failures propagate and malformed or oversized files throw `MIDIFileReadingError`.
The default `MIDIFileReader.Limits` allow 64 MiB, 4,096 tracks and 1,048,576 events in total,
including meta events. Callers can adjust these limits and cap the last tick per track.

- Format 0 has one track, format 1 has simultaneous tracks and format 2 has independent sequences.
  Events stay in file order within each track. There is no implied order across tracks at the same tick.
- The division preserves ticks per quarter note or a signed SMPTE rate and ticks per frame.
  Tick positions are integers. The SMPTE code −29 represents 30,000/1,001 frames per second.
  A timing consumer must resolve conflicting declarations and check values such as zero tempo
  or a zero meter numerator before using them.
- Event IDs are zero-based track and event ordinals scoped to one source.
  `file.bytes[event.byteRange]` gives the exact bytes including the delta and any running-status omission.
  Channels are zero-based. A zero-velocity note-on keeps its original status and counts as a release.
  The reader leaves note pairing, instrument selection, timing and transcription to the caller.
- Track and instrument names remain bytes. Other metadata and individual SysEx packets retain their payloads.
  Unknown chunks and extensions to recognized events remain available in `file.bytes`.

## Write a new file at exact ticks

```swift
import MIDIFile

let bytes = try MIDIFileEncoder().encode(
    format: .singleTrack,
    division: .ticksPerQuarter(480),
    tracks: [[
        .init(tick: 0, message: .tempo(microsecondsPerQuarter: 500_000)),
        .init(tick: 0, message: .channel(.init(kind: .noteOn, channel: 0, data1: 60, data2: 96))),
        .init(tick: 480, message: .tempo(microsecondsPerQuarter: 400_000)),
        .init(tick: 960, message: .channel(.init(kind: .noteOff, channel: 0, data1: 60, data2: 0))),
        .init(tick: 1440, message: .endOfTrack),
    ]]
)
```

Each `MIDIFileEncoder.Event` pairs an absolute `UInt64` tick with a `MIDIFileDocument.Message`.
The encoder preserves each track's order, including at equal ticks. It never sorts or quantizes these events.
Use tick zero for track names and sequence numbers. A sequence number must precede channel and
SysEx events in its track. Formats 0 and 1 share one optional sequence number across the file.
In format 2 each track has its own sequence.

In format 1 the tempo map and any SMPTE offset belong in the first track.
For interoperability, also put the sequence number and shared meter there.
Place an SMPTE offset before the first nonzero delta and any transmitted messages.

- Supply one track for format 0 or 1–65,535 tracks for formats 1 and 2. Use 1–32,767 ticks per quarter
  or one of the four SMPTE rates with 1–255 ticks per frame.
- Each tick must be at least the previous tick. Each delta from the start or previous event must fit
  in four variable-length bytes (at most 268,435,455). The same limit applies to a single payload's byte count.
- Give `data2` for every channel message except program change and channel pressure. Channels are 0–15
  and data bytes are 0–127. Tempo, meter and key changes use SMF field values.
- Use `.meta(type:data:)` for opaque metadata or a known event's full payload with extension bytes.
  The same placement and field checks apply to typed and raw metadata. A sequence number needs two
  bytes and a channel prefix needs a value of 0–15. An SMPTE offset uses the frame numbering encoded
  in its hour byte, including skipped drop-frame labels, and hundredths of a frame.
  Sequencer-specific data begins with a one-byte ID or a three-byte ID starting with zero.
  Only those ID bytes must be seven-bit values.
- Supply each SysEx packet separately, including the final 0xF7 in the terminating payload.
  A standalone 0xF7 escape accepts arbitrary bytes.
- Use a final `.endOfTrack` to retain a trailing rest. If omitted, the encoder ends the track
  at its last event, or tick zero for an empty track.

To share an original file, use `file.bytes`. New files have a standard six-byte header payload,
track chunks and freshly encoded running status. Mapping decoded messages into new events omits
unknown chunks, header extensions and extra bytes beyond recognized metadata fields.

Encoding is synchronous and throws `CancellationError` on task cancellation.
`MIDIFileEncodingError` reports invalid input or excessive output size. Track and event indices
are zero-based within the supplied arrays. An invalid event identifies the input that fails validation.
If a track ends implicitly during a SysEx message, the index points to its last unfinished packet.
`maximumFileBytes` defaults to 64 MiB and each track's
encoded length must fit in 32 bits. Reader limits are configured separately.

## Encode scheduled channel events

```swift
import MIDIFile

let bytes = try MIDIFileEncoder().encode(
    ticksPerQuarter: 480,
    quarterBPM: 120,
    tracks: [[
        .init(beat: 0, status: 0x90, data1: 60, data2: 96),
        .init(beat: 1, status: 0x80, data1: 60),
    ]]
)
```

This adapter writes format 1 with a leading tempo track. Supply each track's chronological
MIDI 1.0 channel messages in nonnegative quarter-note beats and one constant tempo.
Leave `data2` at zero for program change and channel pressure. Each absolute `beat * ticksPerQuarter`
rounds independently to the nearest tick and `60_000_000 / quarterBPM` must be in 1–16,777,215
before rounding to integer microseconds per quarter. Halfway values round up.
The adapter preserves the supplied order when events land on the same tick.

The recital builder uses 60 BPM because it has already converted event times to seconds.
Rounding absolute positions prevents cumulative timing drift and can change generated playback bytes
for fractional ticks. These bytes are generated from the playback schedule and do not identify the archive.

## Test on macOS

```sh
swift test --package-path Packages/MIDIFile
swift test --package-path Packages/MIDIFile -c release
```

The tests read original SMF fixtures and check encoded files against expected bytes and decoded events.
The package retains the repository's existing deployment targets.
For separate native integration on visionOS 27.2, follow the [project test instructions](../../docs/testing.md).

```sh
cd Packages/MIDIFile
xcodebuild test -scheme MIDIFile -destination 'platform=visionOS Simulator,id=<visionOS-27.2-device-UUID>,OS=27.2' -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO
```
