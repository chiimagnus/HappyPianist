# MIDIFile

A standalone Swift package for Standard MIDI File encoding. It uses AudioToolbox and has no package dependencies, device connection, notation or playback policy.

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

The caller supplies each track's chronological MIDI 1.0 channel messages and a constant tempo. Beats are quarter-note beats, not seconds. The encoder does not interpret score timing, choose channels, quantize controllers or sort events at equal times. Currently it supports the channel-event output path used by reference playback and Take export; a general SMF reader, multiple tempos, arbitrary metadata and lossless round trips are not yet implemented.

The package retains the repository's existing visionOS deployment declaration; native acceptance uses visionOS 27.2.

```sh
cd Packages/MIDIFile
xcodebuild test -scheme MIDIFile -destination 'platform=visionOS Simulator,id=<visionOS-27.2-device-UUID>,OS=27.2' -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO
```

Tests independently decode the generated SMF bytes to check tempo, resolution, channels, event order and multiple tracks. They do not use the encoder's underlying native decoder as an oracle.
