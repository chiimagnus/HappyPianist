# MusicXML

Standalone MusicXML/MXL reader for Swift. Dependencies: MusicCore (shared score facts) and ZIPFoundation (MXL container reading, MIT license). There is no HappyPianistCore, Practice, rendering or real-time MIDI dependency.

```swift
import MusicXML

let score = try MusicXMLParser().parse(data: xmlBytes)
let parts = score.partMetadata
let notes = score.notes
// Use parse(fileURL:) for .xml, .musicxml and .mxl files.
```

The reader preserves the parsed source part/staff/voice, source identities, measure spans, pitch and written rhythm, supported attributes, direction events, instrument metadata and supported repeat/ending directives. Partwise and timewise documents (UTF-8/UTF-16) and MXL containers are supported; the URL entry point validates the file and archive limits. The caller retains the original bytes for features beyond this reader's parsed subset. This is not a lossless XML document model or a full MusicXML conformance validator; arbitrary valid notation extensions, timing systems and unimplemented elements are not guaranteed to be interpreted. There is no writer yet.

Filtering parts and explicitly expanding supported playback structure are separate operations. Parsing neither chooses a piano nor merges independent instruments, assigns hands or interprets performance. HappyPianist's instrument classification and playback policies live in Practice.

The package preserves the existing visionOS 26 deployment declaration. Native tests use visionOS 27.2; the host's offline macOS tool remains a separate consumer.

```sh
cd Packages/MusicXML
xcodebuild test -scheme MusicXML -destination 'platform=visionOS Simulator,id=<visionOS-27.2-device-UUID>,OS=27.2' -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO
```

Tests build their own XML and ZIP inputs. No private library scores are distributed with this package. ZIPFoundation's license is distributed by its source package.
