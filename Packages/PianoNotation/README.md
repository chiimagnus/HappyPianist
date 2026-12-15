# PianoNotation

Native SwiftUI piano notation engine. It consumes MusicCore's written score, measure spans and optional playback occurrence overlays; it has no dependency on MusicXML, MIDIFile, MIDIIO, ScorePreparation, or the HappyPianist app. Layout and rendering share the existing grand-staff geometry. The app remains responsible for score selection and playback state.

```swift
import MusicCore
import PianoNotation
import SwiftUI

let id = ScoreSourceNoteID(
    partID: "P1", sourceMeasureIndex: 0, sourceMeasureNumberToken: "1",
    staff: 1, voice: 1, sourceOrdinal: 0
)
let note = ScoreNotationProjection.SourceNote(
    id: id, chordID: id, writtenOnTick: 0,
    writtenDurationTicks: ScoreTimebase.ticksPerQuarter,
    writtenPitch: .init(step: "C", octave: 4), writtenRhythm: .init(noteType: .quarter)
)
let score = ScoreNotationProjection(sourceNotes: [note])
let view = GrandStaffNotationView(projection: score, measureSpans: [], context: GrandStaffNotationContext())
```

A consumer may supply an overlay, focused hand, and scroll-tick provider; none is required for static notation. The bundled Bravura 1.392 face is registered once by the renderer via CoreText, with no host Info.plist entry. `PianoNotationFont.register()` can be used to check the resource before presenting the view. Failure is explicit instead of rendering substitute music glyphs. The font is distributed under the [SIL Open Font License 1.1](Sources/PianoNotation/Resources/Bravura-OFL.txt), unchanged from the existing resource.

Layout consumes MusicCore's typed appearance values; preserved source text does not drive ink decisions.
Piano staff defaults, measured glyph geometry, displayed tuplet grouping and lyric underlay relationships belong to this package.
Tuplets and lyric connectors use the current displayed notes and measured anchors, including staff mapping, visibility and available glyph ink.

Hairpin style resolution happens during layout, not rendering.
Invalid styles or out-of-range display offsets use valid defaults.
Vertical displacement and opening are limited to 64 staff spaces, and individual horizontal offsets to the score width plus 256 staff spaces.
Inconsistent explicit horizontal positions fall back to rhythmic anchors.
These are rolling-layout limits, not alterations of written or playback facts.

## Verification

The engine is developed and accepted independently on macOS, without an App or Simulator. The deployment declarations remain unchanged; visionOS-specific product integration is verified separately by R1.

```sh
swift test --package-path Packages/PianoNotation
swift test --package-path Packages/PianoNotation -c release
```

Run from the repository root. See [notation engine acceptance](../../docs/testing.md#notation-engine-acceptance) for cross-package, visual and product integration checks.

Independent tests cover written-only geometry, glyph resources, actual pixel rendering and header invariance, including clipped hairpins with preserved opening, explicit placement, niente and line styles. Real MusicXML-to-notation and score preparation and playback integration tests remain in HappyPianistCore and the App host; they do not become dependencies of this package.
