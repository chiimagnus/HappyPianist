# Native performance export

This offline developer tool uses the existing MusicXML and Practice modules.
It exports shared musical facts for native R1 candidates and archives.
It does not add a macOS application target.
Run the commands below from the repository root.
The explicit macOS 15 triple belongs to this tool; native tests still use the
visionOS Simulator package suite in [docs/testing.md](../../docs/testing.md).

A complete native music plan, an actual native motion candidate, and same-version full-performance review are separate requirements. A successful export does not promote a file into the product.

## One authoritative performance

R1 preparation builds the physical ownership table, projects the native transport
and mechanical contact intervals, then selects both hands and fingers before
`PracticePreparationService` returns the complete `ScorePerformancePlan`.
Audio, keys and motion consume that selection through the existing autoplay and
contact timelines; exporters do not make a second hand or finger decision.

MusicXML source/occurrence identities, written timing, staff/voice, ties, tempo,
velocity, controller events and interpretation provenance remain traceable.
The planner uses all 88 finite key contact intervals from the exact supplied
`piano-geometry.json`, including key widths, pivots and the keyboard SHA-256.

R1 candidates use `performanceSchemaVersion: 2` and the native physical key plan
schema 3 under `r1-piano-physical-ownership-v6`. `notes` is the only playback array:
audio, keys and hands consume these canonical physical strokes.
Same-key, same-tick logical attacks share one strike with the maximum source velocity.
Each stroke retains its representative `attackEventID`, complete `attackEventIDs`,
logical `owners` intervals, `handSourceEventID`, optional `rearmForEventID` and
`physicalProvenance`. `tick` / `offTick` and `nativeTime` / `nativeRelease` are the
physical stroke's native on/release facts. Measure, staff, voice and `sourceID`
identify its attack source, which can differ from the retained hand owner.

`logicalNotes` retains every complete logical note event, including written and
performed timing, tie contributors, velocity, source fingering and provenance.
Those logical facts are not duplicated inside the physical `notes` array.
The attack groups must partition every logical attack exactly once; missing,
duplicate, foreign or split groups are rejected. Conflicting explicit hands or
fingers remain errors. Different logical owner ends and notation identities remain intact.
The exporter checks this whole table against the rebuilt native plan, then checks
every stroke, owner and transport command against that same plan.
The native exporter verifies the logical and physical references; downstream audio and motion consume the same plan.

For canonical R1 performance data, `release == physicalRelease == nativeRelease + leadInSeconds`.
The same native physical note-off drives audio and key release. A logical note can
remain owned through multiple physical strokes; its own performed off stays in
`logicalNotes`. The transport's retrigger safety rule cannot silently replace a
planned physical off: any command mismatch blocks the candidate.
When the preparation service enables performance timing, these R1 export paths
also reject an explicit release offset on a note that starts or continues a tie,
including an explicit zero. This is an unresolved performance interpretation,
not a claim that the XML is invalid. Release offsets on the final tie note remain
supported; the native generic interpretation and historical diagnostic paths are unchanged.
The current parser does not retain tie `time-only` conditions. Candidate and
mechanical reconstruction inputs explicitly reject that attribute on `tie` or
`tied`, including an empty value. This presence check uses the original XML,
including the existing safe MXL reader, and does not invent repeat-specific tie semantics.
Native preparation uses the XML parser to identify the actual root element and
its declared encoding. UTF-8 and UTF-16 work for partwise, timewise and MXL inputs;
long headers and multibyte titles do not depend on a fixed byte prefix.
MXL container rootfile lookup treats the existing default namespace and its
equivalent prefix spelling alike; archive path and extraction checks still apply.
Comments containing tie-like text remain comments, while actual unsupported
attributes are rejected before any candidate is written.
`soundOff` includes the native CC64 interpretation and can be later than release.
At an equal tick the native transport sends note-off before CC64, so sustain is
determined by the pedal state immediately before release; a same-tick pedal-up
ends any sustained voice at that release time.
An exporter-only shortened physical release cannot become a canonical native plan input,
even when a legacy sustain calculation would preserve the audible duration.

The source edition matters. The original Satie MusicXML contains no pedal events;
the existing `performance.musicxml` is an explicitly edited performance edition.
Its pedal/tempo/release edits are documented in [scores/README.md](../../Resources/Music/satie-gymnopedie-1/README.md).
Those edits must not be described as markings in the original score.
The generated edition keeps internal editorial labels in hidden `other-direction`
elements; they are not visible performance instructions. Declared dynamics remain
musical markings, and copyright credits follow MusicXML identification order.
Current diagnostic candidates with further exporter-only release changes remain diagnostic.

## Prepare a private source candidate

Use a new output path outside the repository (or within `.build`). This command does not copy a local
score into tracked or public files, grant redistribution rights, or replace an existing file.
The candidate title uses the document's movement title, then its work title,
then the source filename when both are absent. Explicit document-level composer
credits are retained in source order; part-level credits do not become the whole
score's composer. Filtering and repeat expansion retain this header metadata.

```sh
swift run --package-path Tools/PerformanceExport \
  --triple arm64-apple-macosx15.0 PerformanceExport \
  --source-candidate "/path/to/selected-local-score.musicxml" \
  /tmp/happypianist-native-candidate.json \
  --interpretation-profile r1-piano-physical-ownership-v6
```

To use a frozen keyboard candidate, append `--keyboard-geometry /path/to/piano-geometry.json`.
The selected bytes drive the complete hand/finger plan and its recorded keyboard hash;
the tool rechecks those bytes before writing. Omitting this option uses the current
reference keyboard geometry. The selected geometry and the source score remain unchanged.

To select the same authored stage as the App, use
`--stage-configuration Resources/Stage/cc0.json --stage-asset-root .` instead.
The shared `Practice.RecitalStageConfiguration` validates the configuration;
the exporter checks every model, rig, calibration, native import contract, geometry
and optional research-motion file against its recorded SHA before preparation and
again before writing. File paths resolve within the explicit asset root (default:
current working directory), independently of the configuration file's location.
The selected stage supplies the keyboard geometry. An additional
`--keyboard-geometry` is rejected rather than silently overriding it.

The receipt prints the configuration ID and its `physicalIdentity`. Those identities
describe the selected inputs; they do not validate character reach, skin contact,
or motion. Presentation scale and facing do not alter the musical plan.
The performance and plan schemas remain independent of a selected performer.

The default selects candidate 0. `--fingering-candidate 0...7` can select another
available complete candidate; an unavailable index fails explicitly.
Alternatively, `--planning-configuration /path/to/configuration.json` supplies the
complete recorded `PianoPerformancePlanningConfiguration`. These two options are
mutually exclusive. A configuration can focus bounded exploration on occurrence
identities, but cannot relax the fixed mechanical timing or span model.
Its exact configuration and candidate index are part of the plan identity.
Each candidate is a whole-score decision: changing one requires fresh complete
motion evidence, rather than splicing a few new fingers into an old trajectory.

The R1 profile is opt-in. Ordinary practice and `.referencePlayback` retain
`generic-score-v1`; the CLI also accepts that profile explicitly.
The R1 profile shortens only eligible same-key zero-gap repeats in the
native plan after tie processing, including shared unison attack groups.
It retains written ticks and adds interpretation provenance with the original and performed off ticks.
Explicit articulation/release offsets, pauses and continuing logical owners
remain protected; only eligible group members ending at the transition can release early.
Within a slur, the narrow R1 rule permits only independent adjacent same-key reattacks
without those explicit constraints or other notation.
A completed tie chain can release early for an independent reattack exactly at its
original end; its single attack, contributing source notes and written end remain
intact. When an independent same-key attack occurs within a held logical note,
the R1 physical plan records a real release/rearm and the next stroke's remaining
owners. The original logical end and the new attack's explicit release remain
unchanged. A continuing owner requires a declared rearm gap fully covered by
native CC64, compatible hand/fingering constraints and complete logical coverage.
The slur and its provenance remain intact. Retired rearticulation v1–v3 and
physical ownership v4–v5 are not accepted as aliases for v6; regenerate archives
from the actual source rather than relabeling their profile or schema.

The candidate preferences are an 80 ms rearm gap, limited to half the inter-onset
interval, and 35 ms attack / 45 ms mechanical release durations.
They are engineering starting preferences, not physiological measurements or an
accepted performance technique. Canonical native ticks remain authoritative.
For an existing positive same-key rearm window shorter than 80 ms, attack and
release share one computed boundary in their 35:45 proportion.
No zero or epsilon gap is invented, and no native off is changed in the exporter.

Each note receives explicit `attackStart` and `releaseEnd` from the Core plan.
The complete `[attackStart, releaseEnd)` occupancy participates in joint hand and
finger planning. Score, user and teacher hand/finger constraints remain hard;
staff-derived and heuristic hand preferences may change without rewriting source facts.
The bounded search retains distinct hand allocations and reports search exhaustion
separately from a contradiction in its discrete occupancy model.
Neither result proves anatomical feasibility or infeasibility.
The 200 mm span is an engineering constraint on finite key contact intervals;
actual skin contact, wrist speed and continuous whole-body motion remain later gates.
The old 20 mm neutral finger-offset proxy is only a ranking preference, not a hard
wrist-speed measurement. Unresolved source interpretation or occupancy blocks export.

## Export the same plan for a native recital archive

The native R1 archive retains the complete Codable `ScorePerformancePlan`.
Export it from the exact source, physical performance and keyboard geometry
being used for that archive:

```sh
swift run --package-path Tools/PerformanceExport \
  --triple arm64-apple-macosx15.0 PerformanceExport \
  --recital-plan /path/to/source.musicxml /path/to/performance.json \
  /path/to/piano-geometry.json /tmp/happypianist-recital-plan.json
```

This command rebuilds and compares the same native plan, canonical logical notes,
physical ownership, timing, tempo, pedal, meter, hands and fingering.
It requires the recorded joint configuration and exact keyboard hash, then rebuilds
the same complete Core selection. A hand, finger or mechanical-gate mismatch identifies the affected
note and fact, so the exact input can be corrected without weakening validation.
Its duration must cover every measure (including final rests), controller,
tempo segment, sounding note and mechanical release. All score boundaries use
the shared schedule's cumulative pauses, including a fermata followed by a final
rest with no transport event. Individual commands keep their event-specific times
when several commands straddle a pause at the same tick.
It writes the unchanged plan only after all inputs remain unchanged.
The native archive uses manifest version 3 with a required keyboard file/hash and no stored audio;
`RecitalArchiveLoader` repeats the same source, geometry and configuration reconstruction.
The output must be a new private file outside the repository or within its
`.build` directory. Existing files, input aliases and other repository paths,
including native resources, are rejected.

The same optional `--stage-configuration` and `--stage-asset-root` flags also work
on `--recital-plan`. The positional keyboard file must match that configuration's
geometry hash. This makes source-candidate generation and frozen-plan reconstruction
check the same selected asset identity without changing the frozen music bytes.

A plan archive is not motion or performance acceptance.
An unaccepted candidate remains an unaccepted candidate after serialization.
The command neither rewrites performance metadata nor creates another round
of wrist evidence or musical interpretation.

## Rebuild the reviewed music corpus

[Resources/Music/recitals.json](../../Resources/Music/recitals.json) owns the exact
source paths/hashes, approved archive destinations and Debug/Release scope.
[Music documentation](../../Resources/Music/README.md) records all five complete
playable source editions, musical counts, measured research windows and retained
source failures. The generator uses the existing Swift commands above for every
complete piece. It does not implement MusicXML interpretation, planning or playback.

```sh
swift build --package-path Tools/PerformanceExport \
  --scratch-path .build/r1-export --triple arm64-apple-macosx15.0 -c release
HP_EXPORT_BINARY="$(swift build --package-path Tools/PerformanceExport \
  --scratch-path .build/r1-export --triple arm64-apple-macosx15.0 \
  -c release --show-bin-path)/PerformanceExport"
python3 Tools/PerformanceExport/prepare_recital_assets.py \
  --binary "$HP_EXPORT_BINARY" --output .build/r1-music-review \
  --stage-configuration Resources/Stage/cc0.json --stage-asset-root .
```

Use a new output directory. The default stage is `Resources/Stage/cc0.json`;
`--piece <registry-slug>` can select one or several reviewed pieces.
An explicit `--keyboard-geometry` remains available for a geometry-only experiment.
The generator writes candidate/plan logs and a report, then separates
`R1Recitals.bundle` (approved public scores) from
`R1ResearchRecitals.bundle` (local research). It continues independent pieces after
a failure and exits unsuccessfully if any selected piece failed.

Every archive contains the complete unchanged source, native physical performance,
full `ScorePerformancePlan`, geometry and SHA-bound manifest. Satie reuses the frozen
candidate 7 performance and reconstructs its exact plan; it is never silently replaced
by the CLI's default candidate 0. Other pieces receive only reviewed provenance
metadata after candidate generation, followed by full native-plan reconstruction.
Configured engraving pages are copied from the tracked music source alongside the
archive, retaining their exact hashes. Accept the entire archive directory, including
those pages; a previously built App is not an asset source.

Each `benchmark.json` records all logical/physical notes, complete duration, pedal and
expanded measure counts, pitch range, and common event-ID-based windows for chords,
octaves, held-note overlap, register changes and adjacent onsets. The stage receipt
is recorded separately from musical identities. A finger-order reversal is only a
discrete study candidate. A rolled chord's very short interval must not be presented
as a sustained playing-speed requirement or a difficulty rating.

A successful full-corpus run also derives three exact Xcode path lists in
`BuildFileLists/`: Debug inputs, Release inputs, and the complete owned output tree
(including temporary and deletion paths). Xcode's script sandbox grants literal paths;
a directory entry does not permit arbitrary descendants. The installation test
regenerates this closure from actual archives and compares the tracked lists.

The generator never installs or replaces product resources. After reviewing a new
output, copy its accepted archives to their registry destinations and its three
`recital-music*.xcfilelist` files into `scripts/`; retain the original production
Satie bytes. Xcode's `install-research-recitals.py` merges only
the reviewed Debug research archives, installs the original private seed paths and
removes them again for Release. It does not copy source recordings or auxiliary MIDI.
Its preflight validates every engraving page and the engraving's score identity as
well as the four musical references. Page paths are included in both configurations'
input lists; the normal Xcode bundle copy owns their installed files. Missing source
pages fail before mutation even when the old built App still contains valid pages.

```sh
python3 scripts/test_install_research_recitals.py
python3 Tools/PerformanceExport/test_stage_selection.py "$HP_EXPORT_BINARY"
```

The native `RecitalCorpusTests` additionally resolve every installed catalog entry
from exactly one actual library source, rebuild the full plan, check every key/notation
attack, and render every complete piece through YDP with audible opening and ending.
Each generated audio file is then reused by the native player to check bounded
play/pause, source-sample seek, natural completion, replay and close. No second
render is needed. Run it in the visionOS Simulator test host described in
[testing](../../docs/testing.md), separately from suites that simulate global audio
interruptions. These checks supplement actual App transport and stage inspection.

## Replace a research motion candidate

The checked-in fixed example uses
[`Resources/Stage/cc0-opening-research.json`](../../Resources/Stage/cc0-opening-research.json)
and the three assets in `Resources/ResearchDemo/opening/`. Running that example
requires neither the historical research ZIP nor an old `.build` directory.
Its Debug selection, frozen identities and playback boundary are documented in
[the fixed Demo configuration](../../docs/configuration.md#固定研究-demo).

[`prepare_research_demo.py`](prepare_research_demo.py) recovers a bounded excerpt
from an explicitly selected historical version-1 bone candidate. It preserves the
source rotations, pelvis samples and exact time knots, uses rest translations/scales
from the same independent native import contract, and retains the contract's authored
morph defaults. It does not solve motion, retarget assets, synthesize missing poses
or claim dynamic morph evidence. Both interval endpoints must already be source knots.

The command below restores the exact historical candidate from the local research
archive and reproduces the reviewed excerpt. On another checkout without that archive,
obtain the actual candidate first; the repository does not recreate its 6,818 source
frames. Those historical frames are not an accepted complete performance. The selected
source must match the configuration's performer, piano and geometry, and the manifest's
performance and plan identities.

```sh
HP_MOTION_ARCHIVE=".github/features/r1-recital-performer/research/2026-12-07/native-performance/r1-t7-opening-wrist-candidates-20261209.zip"
mkdir -p .build
HP_RESEARCH_DIR="$(mktemp -d "$PWD/.build/r1-research-replacement.XXXXXX")"
HP_MOTION_SOURCE="$HP_RESEARCH_DIR/R1ResearchMotion.json"
unzip -p "$HP_MOTION_ARCHIVE" both-wrists/R1ResearchMotion.json > "$HP_MOTION_SOURCE"
printf '%s  %s\n' 'c5aefa461c5df436c2e7284e85ac527eafce60ea2e38f08d87ce560366141d1f' "$HP_MOTION_SOURCE" | shasum -a 256 -c
cp Resources/Stage/cc0-opening-research.json "$HP_RESEARCH_DIR/configuration.json"

python3 Tools/PerformanceExport/prepare_research_demo.py \
  --source "$HP_MOTION_SOURCE" \
  --configuration "$HP_RESEARCH_DIR/configuration.json" \
  --asset-root . \
  --manifest Resources/App/R1Recitals.bundle/SeedScores/R1Reference/manifest.json \
  --start 0 --end 3.4408333333333334 --title '双腕起动候选' \
  --output "$HP_RESEARCH_DIR/research-motion.json" --write-reference
```

For that exact source and title, the result has 111 frames, 61 joints and eight morph
rows, and is byte-identical to the checked-in `research-motion.json`.
`--write-reference` updates only the copied configuration's `researchMotion` file/hash
and writes its adjacent `configuration.json.inputs.xcfilelist`. The generated file
reference is relative to the explicit asset root; keep the output within that root.
Select this copied configuration through the existing
[stage build settings](../../docs/configuration.md#选择研发舞台) to compare it in the App.
The fixed baseline remains separate from the replacement candidate.

The recovered source records no `calibrationSHA256`, so its profile deliberately has
`calibration: null`. Attaching a later calibration would invent provenance and is
rejected. A source with a calibration identity must match the selected calibration.

Future producers may emit `research-local-trs/v1` directly and enter the same Debug
stage-configuration and playback path without this historical-source adapter.
Such a candidate still needs matching musical/physical identities, a complete joint
and morph binding, and complete frames for its declared interval. Update its copied
profile and regenerate the adjacent input list using the documented stage installer.
Native playback, transport controls and continuous visible skin motion must then be
reviewed for that candidate; file generation alone does not transfer the fixed
Demo's acceptance or satisfy the formal complete-motion gate.

## Replan actual hands or initialize mechanical gates

The existing comparison command checks the selected MusicXML against every frozen
occurrence before replanning. Unsupported JSON fields are rejected.

```sh
HP_CANDIDATE_DIR="$(mktemp -d /tmp/happypianist-mechanical-candidate.XXXXXX)"
swift run --package-path Tools/PerformanceExport \
  --triple arm64-apple-macosx15.0 PerformanceExport \
  --hand-allocation-probe \
  "/path/to/the-exact-source.musicxml" /tmp/happypianist-native-candidate.json \
  Resources/Piano/piano-geometry.json \
  "$HP_CANDIDATE_DIR/candidate.json" "$HP_CANDIDATE_DIR/report.json" \
  --hand-policy native-source/v1 --initialize-mechanical-gates
```

For current R1 candidates, `--initialize-mechanical-gates` checks the Core-owned
gates and selected hands/fingers without replacing them.
Generic diagnostic candidates use the same mechanical helper while retaining
native and physical releases. The report is discrete planning evidence only;
it cannot make a legacy exporter-shortened off eligible for the native R1 plan.

Current `performanceSchemaVersion: 2` accepts only `native-source/v1`:
changing its physical hand ownership requires rebuilding the Core plan.
Legacy keyboard-distance release initialization cannot rewrite canonical strokes.

For generic legacy diagnostics, `wide-chord-highest-note/v1` considers left-hand chords with at
least three simultaneous attacks and a span wider than an octave.
It can move the unique highest pitch to the right hand only when explicit source,
user or teacher instructions permit it, the maximum span strictly decreases at
affected boundaries, and full native planning/occupancy checks pass.
The comparison default remains this named wide-chord policy; native archive export requires the canonical plan.

In the current R1 physical table, `sourceHandAssignment` retains the source
physical owner's hand before joint selection, identified by `handSourceEventID`;
the raw logical assignments remain in `logicalNotes`.
`performanceHandAssignment`, the selected `finger` and `handAssignmentReason`
record the Core decision separately. Source fingering remains source notation.
In generic legacy diagnostics, `sourceHandAssignment` retains the logical assignment.
Replanning clears old transfer and wrist metadata and records
`motionEvidenceInvalidation`. Existing experiment outputs are not overwritten.

The read-only `--fingering-probe frozen.json report.json` remains available for
native planner comparisons. It does not verify source MusicXML and cannot produce
a publishable performance or actual motion evidence.

## Native motion boundary

The former TypeScript/Three.js solver, wrist snapshot commands and their output formats were retired together. Their implementation and research fixtures remain recoverable in Git at `b6531d27`. They are not inputs or acceptance gates for new native candidates.

The Swift commands above validate musical facts, physical key ownership, hand/finger selection and discrete timing. They do not solve actual skin contact or certify continuous movement. The current native research and same-version performance gates remain in the [R1 plan](../../.github/features/r1-recital-performer/plan-p1.md).

## Verify the tool contract

```sh
swift build --package-path Tools/PerformanceExport --triple arm64-apple-macosx15.0
HP_EXPORT_BIN="$(swift build --package-path Tools/PerformanceExport \
  --triple arm64-apple-macosx15.0 --show-bin-path)/PerformanceExport"
python3 Tools/PerformanceExport/test_recital_plan.py "$HP_EXPORT_BIN"
```

The suite runs the real Swift executable against authored fixtures, exact source/keyboard hashes, complete canonical ownership, protected output paths and real score reconstruction. The historical 469-note Satie JSON is retained solely as a negative regression fixture; it is not a default performance.
