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

The package retains the repository's deployment declaration; acceptance uses visionOS 27.2 only.

```sh
cd Packages/MIDIIO
xcodebuild test -scheme MIDIIO -destination 'platform=visionOS Simulator,id=<udid>,OS=27.2' \
  -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO
```

Native port and enumeration tests do not send to connected physical devices. Virtual source/destination loopback tests are opt-in with `TEST_RUNNER_MIDIIO_VIRTUAL_ENDPOINT_PROBE=1` on a test runner with virtual endpoint creation permission. The current visionOS 27.2 simulator returned `kMIDINotPermitted (-10844)` for both virtual endpoint creation APIs; those loopback tests and actual hardware output remain unverified, not passed. No permission or device configuration is changed by the tests.
