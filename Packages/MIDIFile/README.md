# MIDIFile

Read Standard MIDI Files in Swift and encode constant-tempo MIDI channel tracks with AudioToolbox.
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

Supply each track's chronological MIDI 1.0 channel messages in quarter-note beats and one constant tempo.
Supply simultaneous events in the intended order. Multiple tempos, arbitrary metadata
and general lossless re-encoding are outside this encoder's scope. Use `file.bytes` for the original file.

## Test on macOS

```sh
swift test --package-path Packages/MIDIFile
swift test --package-path Packages/MIDIFile -c release
```

The tests read original SMF fixtures and independently check the AudioToolbox encoder's output.
The package retains the repository's existing deployment targets.
For separate native integration on visionOS 27.2, follow the [project test instructions](../../docs/testing.md).

```sh
cd Packages/MIDIFile
xcodebuild test -scheme MIDIFile -destination 'platform=visionOS Simulator,id=<visionOS-27.2-device-UUID>,OS=27.2' -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO
```
