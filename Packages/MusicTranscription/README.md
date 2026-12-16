# MusicTranscription

Select one logical piano, inspect its timing declarations and infer a revisable written reading.
This Swift package depends on [MIDIFile](../MIDIFile/README.md) and [MusicCore](../MusicCore/README.md).
It does not project a complete score or import MIDI into the product.

```swift
import MIDIFile
import MusicTranscription

func inspectPiano(_ file: MIDIFileDocument) throws -> MIDIPianoTimeline? {
    let selection = try MIDIPianoSelection.inspect(file)
    if let issue = selection.selectionIssue {
        print(issue, selection.streams)
        return nil
    }
    return try selection.select()
}
```

When a choice is needed, present the streams and their evidence, then pass a nonempty set
of IDs from the same inspection to `selection.select(ids)`. IDs identify track, port,
device and wire channel within one document. Another file may reuse the same values.
Discard the choice when the document or its generation changes.
Inspect and select in a worker task. Both operations check task cancellation.

- Inspection validates port and channel routing across the file before listing candidates.
  Format 2 requires selection of one sequence. Only its timing declarations are evaluated.
- Selection uses the instrument name when available, then the track name.
  A MIDI channel prefix scopes names, meter and key until the next channel message or prefix.
  A narrow set of English piano labels supports automatic selection. Combining tracks
  also requires matching routing and one program source affecting attacks.
- Program numbers are hints. Bank Select takes effect at Program Change. A pending
  bank alone cannot change a known active patch or make that patch uncertain.
  Each stream reports programs known at its own attacks. A later command cannot identify
  an earlier sound. Concurrent writers can agree on some fields and disagree on others.
  A disputed bank byte stays unknown until that byte is set again. Repeating the program
  alone cannot clear it. Ambiguous setups, custom banks and unknown instruments may
  require confirmation. A choice cannot merge conflicting known patches on one route.
- The timeline retains the original document and the order within each selected track.
  Control changes, program changes, channel pressure and pitch bend affect the full route,
  even when another track on that route contributes no selected attacks.
  A release from another track follows a uniquely identified attacking stream.
  Overlapping attacks on one key can leave several possible owners of a release.
  Selecting only some of them throws `ambiguousRelease` with the original release ID.
  Select all the possible owners together to retain the event once, or leave them
  all out. This does not assign individual note pairs. An unresolved release across
  ports or devices blocks affected streams.
- Explicit tempo, meter and key changes retain event IDs. At a shared tick, each selected
  channel sees the track's common and channel-specific declarations in file order.
  Without an FF20 channel prefix, a playing track addresses its selected channels,
  while a separate conductor track addresses all selected channels.
  Each channel's final value stays in effect until that channel receives a new one.
  Parallel updates take effect together before comparison. Earlier revisions remain
  visible and a shared declaration keeps a single source ID.
  Matching final declarations on different tracks coalesce with all sources.
  Conflicting final values or unusable timing values raise errors with source IDs.
  Tracks at the same tick have no implied priority. Format 1 uses tempo from all tracks,
  meter from the first track and selected or conductor tracks, and key from selected
  or conductor tracks.
- The PPQN playback default before an initial tempo is 120 BPM. `usesInitialDefaultTempo`
  distinguishes that case from an explicit declaration. SMPTE keeps its own rate.
  Missing meter and key remain absent.

## Reading the rhythm

Call the rhythmic reader on the selected timeline in the same worker task.
Keep the timeline for playback and rerun the reader when the interpretation changes.

```swift
import MusicCore

func readRhythm(_ timeline: MIDIPianoTimeline, confirmedMeter: ScoreMeter?) throws -> MIDIPianoRhythm {
    var options = MIDIPianoRhythm.Configuration()
    options.initialMeter = confirmedMeter
    return try MIDIPianoRhythm.infer(from: timeline, configuration: options)
}
```

- Preserve the source bytes, selected event IDs, configuration and `MIDIPianoRhythm.version` together.
  Look up an event using `result.timeline.source.tracks[id.track][id.index]`.
  A note ID addresses the original attack. Its release ID, when known, addresses the physical key-up.
  CC64, CC66 and CC67 remain separate events. They never lengthen the notated gate.
  Events at the same tick retain their order within each track. Different tracks have no priority.
  Channel stops (CC120 and CC123–127) never supply a key-up ID. When a stop can occur
  before or after an attack, the group remains ambiguous even with track confirmation.
  A confirmed track-local pairing requires one ordered pair per track.
  A missing or ambiguous release, a channel stop or a zero gate can leave the note without fragments.
  Check `issues` before using a reading. Do not treat an empty fragment list as a rest.
- The written axis has **80,640 units per quarter**. This is 21 times the shared 3,840 grid,
  so sevenths and ninths can coexist with binary, triplet and quintuplet values.
  Measure indices and the local part ID describe the reading. They are inferred identifiers.
  Each fragment carries its exact interval, `ScoreWrittenRhythm`, optional tuplet and ties.
  Rests describe shared silence across the piano. For an unknown duration, the reader withholds
  rests from the start of the affected bar while any ordering could leave a key down.
  A later release or stop can restore the rest of a complete bar from the next writable boundary.
  A zero gate or an unresolved ending in a padded measure can leave a whole bar without rests.
  If an unresolved attack snaps to the next barline at or beyond its possible end,
  both bars can lack rests. A blank bar alone establishes neither silence nor a held key.
  Very short gaps between incompatible subdivisions remain explicit `unresolvedRest` ranges.
  These units cannot be passed directly to playback or a 3,840-unit consumer.
- PPQN uses the source division and the active notated 32nds per MIDI quarter.
  SMPTE uses the exact frame rate plus explicit tempo changes to derive musical beats.
  A missing initial musical tempo for SMPTE requires a confirmed rate or a beat map.
  A complete `quarterAnchors` map lists source ticks of consecutive written quarters from tick zero
  through the end. It also handles free timing. No option alters the source clock.
- A source meter has priority. Supply `initialMeter` only before the first declaration.
  Without one, repeated velocity accents can suggest a meter. Inconclusive evidence yields `chooseMeter`.
  A repeated accent phase can suggest a pickup only when an earlier attack and an aligned ending support it.
  Set `pickup` to a confirmed duration or zero for a full first bar. A meter change off the resulting
  bar grid needs a correction. The final measure can be padded, as reported by `paddedLastMeasure`.
- The default timing considers binary values down to 1/256 quarter, dots and syncopation.
  Expressive timing allows greater attack spread. An attack and gate already on the binary
  grid through 1/16 quarter keep their positions unless a larger group supports another reading.
  A finer declared beat unit takes precedence. A short release near the next beat can have
  a longer alternative without changing the selected duration or the original release.
- A tuplet candidate uses one track and spans 1/4, 1/2, 1 or 2 quarters within a bar.
  Two-quarter groups can start on either quarter. The reader looks for 3, 5, 7 or 9 slots.
  One missing attack can mean a rest or a sustained slot when the remaining gates support it.
  For unequal seven-in-eight and nine-in-eight readings, it also compares at least four distinct
  onsets and the fit of their gates. `alternativeTuplet` records competing intervals,
  ratios and source IDs. A nine-note reading can also reflect nested triplets.
  Other divisions, arbitrary nesting, incomplete groups, detached durations, ornaments
  and repeated structures cannot be recovered uniquely. `uncertainTiming` marks weak placements.
  `possibleDetached` gives an alternate endpoint. The absence of issues does not prove a match
  to the author's score.
- The reader handles a single meter component with 1–255 beats and a power-of-two denominator
  through 1,024. A free meter or an unsupported positive meter yields `unsupportedMeter`.
  Empty or nonpositive components and conflicting initial declarations yield `invalidMeter`.
  A reading has limits of 65,536 measures and 1,048,576 written fragments, including rests.
  Unrepresentable rhythms, inseparable repetitions and excessive output raise explicit errors.
  No partial performance or replacement file is created.

## Reading staves, voices and pitch

Pass the rhythmic reading to the voice reader in the same worker task.
When someone has reviewed the result, rerun with their corrections for this same source and rhythmic reading.

```swift
func readVoices(_ rhythm: MIDIPianoRhythm,
                corrections: [MIDIPianoRhythm.EventID: MIDIPianoVoices.Correction]) throws -> MIDIPianoVoices {
    var options = MIDIPianoVoices.Configuration()
    options.corrections = corrections
    return try MIDIPianoVoices.infer(from: rhythm, configuration: options)
}
```

- Every result note keeps the original attack ID, including attacks without a writable duration.
  `rhythm` still owns the unmodified timeline, key-up pairing, meter and written fragments.
  Voice and staff never determine hand, fingering, articulation or playback.
- Reviewed notes and streams take priority over explicit staff labels and then register separation.
  Conflicting staff labels do not count as evidence. When equally supported register splits disagree,
  the intervening streams still require local context. Staff assignments without confirmation are suggestions.
- The selected spelling and optional alternative represent the same MIDI key.
  An explicit key signature applies at the original attack; a held note keeps its spelling across a change.
  Without a declared key, the reader does not claim to infer the author's key or spelling.
- A voice may cross staves; incompatible overlaps or two copies of the same key cannot form one chord.
  Per-voice rests fill gaps in measures where that voice has notes. A fully inactive measure does not get
  an additional rest for every dormant voice. Use `rhythm.rests` for silence shared by the whole piano;
  absence of a per-voice rest is not evidence of a held key or silence.
  A possible held key blocks rests only in the affected interval; the range remains in `unresolvedRests`.
- Preserve source identity, both configurations and `MIDIPianoRhythm.version` and
  `MIDIPianoVoices.version` together. Review event-based corrections when the source or reading changes.
  Voice IDs are local to a reading, not original MusicXML voice labels. Corrections cannot invent a duration
  or change the key. Overlapping voice assignments, unknown inputs and more than 128 simultaneous
  independent lines raise explicit errors instead of creating partial output.

From the repository root, run `swift test --package-path Packages/MusicTranscription -j 2`.
The target declares visionOS 27.2 and supports independent macOS tests.
