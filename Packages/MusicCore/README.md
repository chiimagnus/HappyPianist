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

Format adapters supply typed written facts and already associated spans.
`ScoreCurvePairing`, `ScoreNoteLinePairing` and `ScoreDoubleTremoloPairing` bind source spans to the supplied note occurrences; `ScoreBeamOccurrences` maps beam members to those occurrences.
Direction lines, endings and wedges arrive with their measure-visit associations resolved.
MusicCore does not interpret format-specific endpoint numbers, declaration attributes, or structure directives.

`ScoreNoteAppearance` and `ScoreFingeringAppearance` carry runtime display facts separately from the existing encoded pitch and fingering values.
Each `ScoreWrittenFingering` binds a fingering to its appearance in source order, including programmatic values without a source ID; only its `ScoreFingering` value belongs to the persisted performance contract.
Declared fingering placement keeps its grouping identity, while `resolvedPlacement` supplies the effective display direction. Adapters resolve source spelling; MusicCore defaults only from an already known typed placement.
Preserved source text is opaque provenance; it does not select rendering behavior.
Staff mappings are explicit, and instrument-specific defaults belong to the consumer.

Source-note and note-occurrence identities must be unique within a projection. A static projection uses each source note once with no performance-event IDs; the caller may supply an explicit occurrence mapping when one exists.
Static barline visits include both associated and unresolved written facts. An explicit visit collection, including an empty one, is used as supplied; unresolved visit order and duplicates remain available for diagnostics.

The package uses the repository's existing visionOS deployment declaration; native acceptance is on visionOS 27.2. The existing offline macOS export tool is tested separately. Public distribution and additional platform support are not claimed.
