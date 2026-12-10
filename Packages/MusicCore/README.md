# MusicCore

Immutable score facts, timing resolution and stable source/performance identities shared by format adapters, notation and product playback.

MusicCore has no package dependencies. It does not parse files, choose instruments, infer fingering, connect devices, or own playback. Construct a `ScoreNotationProjection` from written notes without a playback plan; optional occurrence associations and overlays represent playback without changing written facts.

```swift
import MusicCore

let id = ScoreSourceNoteID(
    partID: "P1", sourceMeasureIndex: 0, sourceMeasureNumberToken: "1",
    staff: 1, voice: 1, sourceOrdinal: 0
)
let note = ScoreNotationProjection.SourceNote(
    id: id, chordID: id,
    writtenOnTick: 0, writtenDurationTicks: ScoreTimebase.ticksPerQuarter,
    writtenPitch: .init(step: "C", octave: 4),
    writtenRhythm: .init(noteType: .quarter)
)
let score = ScoreNotationProjection(sourceNotes: [note])
```

Written wedges use `ScoreWedgeEvent`, including independent written/playback ticks and endpoint identity. `ScoreWedgePairing` resolves source spans using document order, number and scope, and exposes unmatched or ambiguous endpoints. In partially damaged document groups it preserves provable complete associations instead of discarding the group or inventing ambiguous spans; it does not interpret velocity. A format adapter expanding repeats or jumps supplies score-local `performedSpanGroup` associations, so consumers never reconnect unrelated endpoints by number alone. Supply them through `ScoreNotationProjection.WedgeEndpoint` for static or performed notation.

Source and occurrence identities must be unique within a projection. A static projection uses each source note once with no performance-event IDs; the caller may supply an explicit occurrence mapping when one exists.

The package uses the repository's existing visionOS deployment declaration; native acceptance is on visionOS 27.2. The existing offline macOS export tool is tested separately. Public distribution and additional platform support are not claimed.
