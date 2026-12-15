# MusicTranscription

Select the streams of one logical piano and inspect their shared timing declarations.
This Swift package depends on [MIDIFile](../MIDIFile/README.md) and [MusicCore](../MusicCore/README.md).
The current output is a source timeline. Score inference and product import remain separate work.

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

From the repository root, run `swift test --package-path Packages/MusicTranscription`.
The target declares visionOS 27.2 and supports independent macOS tests.
