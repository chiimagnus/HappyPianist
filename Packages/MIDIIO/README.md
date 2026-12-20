# MIDIIO

Independent Swift package for the existing CoreMIDI device transport: endpoint enumeration and selection, MIDI 1.0/2.0 input, timestamped MIDI 1.0 output (CoreMIDI converts for the destination protocol), scheduling, flush, and resource lifecycle. It depends only on Apple system frameworks, not MIDIFile, MusicXML, notation, practice, or product diagnostics. Direct native MIDI 2.0 output is not currently provided.

```swift
import MIDIIO

let input = CoreMIDIInputEventSourceService()
let events = input.midi1EventsStream()
try input.start()
defer { input.stop() }
for await event in events {
    print(event.kind, event.channel, event.source)
    break
}
```

Use `midi2EventsStream()` for native MIDI 2.0 input and `CoreMIDIOutputService` for output. An optional issue handler receives typed communication facts; it must not block or reenter the service. The consumer owns logging and persistence. Source streams preserve the existing all-notes-off discontinuity marker on overflow; downstream state recovery is the consumer's responsibility.

## Verification

Run from the repository root on macOS:

```sh
swift test --package-path Packages/MIDIIO
```

Default port and enumeration tests do not send to connected devices. To test virtual source and destination loopback on a runner that permits virtual endpoints, set `MIDIIO_VIRTUAL_ENDPOINT_PROBE=1` for SwiftPM or `TEST_RUNNER_MIDIIO_VIRTUAL_ENDPOINT_PROBE=1` for Xcode test injection. A disabled probe or a permission failure is not loopback or hardware coverage; the test does not change system permissions. See [platform test entry points](../../docs/testing.md#运行入口).
