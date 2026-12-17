# MusicXML

An independent typed MusicXML/MXL SDK for Swift. The package depends only on ZIPFoundation for compressed containers; it has no MusicCore, HappyPianistCore, renderer, or product dependency.

## Read a score

```swift
import MusicXML

let parser = MusicXMLParser(ticksPerQuarter: 960)
let score = try parser.parse(fileURL: scoreURL)
// For XML bytes already in memory: try parser.parse(data: xmlBytes)

let parts = score.partMetadata
let notes = score.notes
let originalFileBytes = score.source?.originalData
```

The resolution is an explicit caller choice. Parsing provides the supported typed format facts: parts and instruments, written pitch and rhythm, notes and notation declarations, editorial scope, meter/key/clef/transpose state, directions, barlines, staff definitions, print and measure layout, and repeat/navigation directives. Unselected parts and non-sounding notes remain available. Parsing does not choose a piano, reduce pitch to MIDI, assign hands, clamp dynamics to a product velocity, or generate a performance plan.

Partwise and timewise XML, UTF-8/UTF-16 input, and MXL containers use the same typed parser. A file is read once under the input limits. For MXL, `source.originalData` is the original container and `source.scoreXMLData` is the selected XML entry, so a consumer can calculate its own file identity without rereading the file. Timewise input is delivered in partwise semantic order without serializing and parsing another XML document.

## Package existing XML as MXL

```swift
if let source = score.source, source.container == .xml {
    let mxlBytes = try MXLWriter().encode(source)
    // The caller chooses the authorized .mxl destination and write policy.
}
```

The writer wraps a standalone MusicXML source returned by `MusicXMLParser` in a
[MusicXML 4.0 container](https://www.w3.org/2021/06/musicxml40/tutorial/compressed-mxl-files/).
A caller-created `MusicXMLSource` does not establish that the SDK parsed the bytes, even if its content compares equal to a parsed source.
Pass the bytes through the parser first; this is not XSD validation.
Packaging retains exactly those XML bytes without requantizing the score or rewriting its encoding or musical content.
A caller may choose a safe relative ZIP path for the score; the default is `score.musicxml`.
Only referenced direction images with supplied bytes are included, and relative image URIs must resolve unambiguously from the chosen score entry.
When combining non-ASCII characters with percent escapes in a URI, percent-encode the non-ASCII characters too, so the effective path is not ambiguous.
Missing, unsafe, conflicting, or unsupported assets (including credit images and linked part files) are reported instead of being silently dropped.
No URI or destination file is opened by the writer.

The returned bytes obey the selected reader safety budgets.
Entries use DEFLATE where possible; an entry whose compression would exceed the reader's accepted ratio is stored instead.
This API does not serialize edits to a score, package alternate scores or renditions, or handle a destination write or overwrite.
For lossless sharing, especially for an existing MXL, use `source.originalData` rather than producing a new ZIP archive.

## Source facts and current values

Source note, notation, direction, measure and occurrence IDs have distinct types. Source references retain original element paths where an element exists; a virtual timewise part has no invented original element. Original bytes, Unicode, raw duration/divisions/offset values, declaration scope and unsupported attributes remain source information.

`MusicXMLRhythm.duration` retains the original units and active divisions even when a note has an explicit type. `MusicXMLTimeDeclaration` records the SDK cursor's projection. Duration, performance offsets and direction offsets keep their respective rounding rules and arithmetic order. A small raw ratio is not an automatic promise that it can be represented at the chosen integer resolution. Unrepresentable rhythm or arithmetic overflow is reported through the typed failure boundary.

A quantity's `isPresent` means a source declaration exists, including invalid or empty text. A note's `hasExplicitDuration` records whether an explicit duration was obtained by the cursor; grace notes can therefore have a raw declaration without that flag. Explicit programmatic `false` values survive structure expansion.

Public typed constructors also support programmatic scores. Structure operations use the current typed arrays and directives; they do not reread the original bytes to replace caller changes. Opaque source attributes are provenance, not a protocol for consumers to implement format decoding.

Each `MusicXMLFingering` carries its own typed `appearance`, including placement, style and visibility. Programmatic fingerings can retain that complete information without a source ID. Placement is derived from this one appearance value; there is no second appearance dictionary keyed by source identity.

Current attribute state is available through `score.timeSignature(atTick:partID:staffNumber:)`, `keySignature(atTick:partID:staffNumber:)` and `clef(atTick:partID:staffNumber:)`. These queries include restored traversal declarations and return nil when no event applies. Meter and key queries without a staff number consider part-wide declarations; at the same tick, a matching staff declaration takes precedence. Clef queries require a staff number, exclude additional clefs and use the last declaration at an equal tick.

`score.effectiveTranspose(for:)` resolves the declaration for a note's written or expanded position, including staff scope (omitted note staff means 1).
`MusicXMLTransposeEvent` retains fractional chromatic semitones, diatonic and octave changes, optional octave doubling direction, and the parsed element and address.
An expanded stream can contain synthetic restoration events without XML provenance; `clearsTraversalState` distinguishes a return to undeclared transposition from an explicit zero.
This lookup neither rewrites the note's written pitch nor generates sounding notes.

Tuplets expose `resolvedShowNumber`, `resolvedShowType` and `resolvedLineShape` with the [MusicXML defaults](https://www.w3.org/2021/06/musicxml40/musicxml-reference/elements/tuplet/) actual, none and straight. Optional declarations and unsupported-token diagnostics remain available. The SDK does not choose an omitted bracket.

Notation playback declarations use `playbackRole`, `playbackMatchingNumber`, `playbackPlacement`, `playbackAccidentalAlter` and `playbackTremoloMarks`. They preserve the existing tolerant lexical interpretation independently of strict written appearance and source pairing. `MusicXMLTremolo.strokes` retains the complete parsed integer; `writtenStrokeCount` limits the written subset to 0…8. Playback support, timing and generated notes remain consumer decisions. Programmatic notation construction derives playback facts from its typed arguments; `playbackMatchingNumber` can supply an already-resolved nonnumeric group identity without fabricating a source token.

## Association and traversal

The SDK owns written-source chord and beam association, tie/slur curves, note lines, non-arpeggiates and double tremolos. Direction-line, ending and wedge association also follows actual measure visits. Their typed results can be mapped into another music model without reinterpreting XML attributes.

The source association APIs include `MusicXMLChordAssociation`, `MusicXMLBeamAssociation`, `MusicXMLCurvePairing`, `MusicXMLNoteLinePairing`, `MusicXMLNonArpeggiatePairing` and `MusicXMLDoubleTremoloPairing`. `score.directionLineEndpoints` resolves directions to their actual containing visits. Typed tuplet and lyric declarations are available; relationships whose input is a renderer's final visible note set remain the renderer's responsibility.

When a consumer needs all six source associations, `MusicXMLNoteAssociations` computes them from one shared canonical source traversal.
The individual association APIs remain available for callers that need one result.

```swift
let expander = MusicXMLStructureExpander()
if let primaryPartID = score.partMetadata.first?.partID {
    let result = expander.expandStructureIfPossible(
        score: score,
        primaryPartID: primaryPartID,
        includedPartIDs: Set(score.partMetadata.map(\.partID))
    )
    let currentScore = result.score
    let wasExpanded = result.didExpand
    let fallbackReason = result.approximationReason
}
```

Separate entry points support repeats/endings only and sound jumps only. Unsupported or unsafe expansion returns the complete input score with a reason; it never publishes a partial traversal. `didExpand` distinguishes successful materialization from a no-op or fallback. Effective tempo merging occurs before traversal, while its read-only source declarations retain their original identities and positions.

Staff, print and measure-style resolution is typed. `referenceAttributeVisits()` and `MusicXMLStaffLayoutTimeline.performedSpans(measures:)` associate source declarations with the current visits. Layout callers can supply explicit default staff numbers; the SDK default is one staff. Display-staff remapping and geometry belong to the caller.

## Input boundaries and validation

The default safety policy keeps the existing 64 MiB raw file limit, 32 MiB per archive entry, 128 archive entries, 64 MiB total uncompressed archive size, and compression-ratio limit of 100. The Data entry point also enforces its raw limit. Import-candidate validation remains a distinct boundary from typed parsing.

The package implements the existing supported MusicXML subset. It is not an XSD conformance validator, general XML editor, glyph catalog, or MusicXML writer. The retained original bytes cover source information outside the interpreted subset. Malformed XML, invalid part metadata, written-rhythm failures, cancellation and unsafe input remain explicit errors.

## Build and tests

```sh
swift build --package-path Packages/MusicXML --target MusicXML
```

Native validation targets visionOS 27.2. The package's existing deployment declarations are unchanged; they are not a promise of validation on older native runtimes. Tests construct their own XML and ZIP inputs. No private library scores are distributed with this package. ZIPFoundation's license is supplied by its source package.
