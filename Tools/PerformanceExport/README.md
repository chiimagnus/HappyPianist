# Native performance export

This offline developer tool uses MusicXML, ScorePerformance, PianoPerformance and the current Practice preparation entry points.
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
ScorePerformance owns the archived plan, physical ownership values, selected planning
values and their existing versioned consistency checks. Audio, keys and motion
consume that selection through ScorePerformance's shared event schedule and contact timeline;
exporters do not make a second hand or finger decision.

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
The independent MusicXML SDK retains typed tie `time-only` declarations, including
an explicitly empty or whitespace value. After one bounded source read and complete
typed parse, candidate and mechanical reconstruction paths check every SDK-recognized
note in the whole source before part selection or repeat expansion. Those paths
reject a present `time-only` declaration on `tie` or `tied`; they do not invent
repeat-specific tie playback. Unknown same-named content that the SDK does not
recognize as a tie declaration does not become a product eligibility rule.
The exporter reuses the prepared score and its original input bytes for identity;
MXL identity covers the original container. The final source, geometry and configuration
change checks still run before writing.
Native preparation uses the SDK to identify the actual root element and its declared
encoding. UTF-8 and UTF-16 work for the supported partwise, timewise and MXL inputs;
long headers and multibyte titles do not depend on a fixed byte prefix.
MXL container rootfile lookup treats the existing default namespace and its
equivalent prefix spelling alike; archive path and extraction checks still apply.
Typed parsing and existing preparation errors precede the product tie check.
Comments containing tie-like text remain comments; no second XML parser or early-stop
guard bypasses full validation.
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
`--stage-configuration Tools/Build/stage-rain-v4.json --stage-asset-root .` instead.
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

The R1 profile is opt-in. Generic `.referencePlayback` retains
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

[Resources/Music](../../Resources/Music/README.md) is organized by song.
Each reviewed `recital/` or `research-recital/` contains the actual plan and
performance plus the selected score, display title and installation path.
The generator uses the existing Swift commands; it does not implement separate
MusicXML interpretation, planning or playback.

```sh
swift build --package-path Tools/PerformanceExport \
  --scratch-path .build/r1-export --triple arm64-apple-macosx15.0 -c release
HP_EXPORT_BINARY="$(swift build --package-path Tools/PerformanceExport \
  --scratch-path .build/r1-export --triple arm64-apple-macosx15.0 \
  -c release --show-bin-path)/PerformanceExport"
python3 Tools/PerformanceExport/prepare_recital_assets.py \
  --binary "$HP_EXPORT_BINARY" --output .build/r1-music-review \
  --stage-configuration Tools/Build/stage-rain-v4.json --stage-asset-root .
```

Use a new output directory. The default stage is `Tools/Build/stage-rain-v4.json`;
`--piece <music-directory-name>` can select one or several reviewed pieces.
An explicit `--keyboard-geometry` remains available for a geometry-only experiment.
The generator writes candidate/plan logs and a report, with each song's accepted
candidate in its own `recital/` or `research-recital/` directory.
It continues independent pieces after a failure and returns a failing exit status
if any selected piece failed.

The source archive retains native physical performance, full `ScorePerformancePlan` and its manifest. The build assembles the unchanged MusicXML and shared geometry from their canonical locations. Satie reuses the frozen
candidate 7 performance and reconstructs its exact plan; it is never silently replaced
by the CLI's default candidate 0. Other pieces receive only reviewed provenance
metadata after candidate generation, followed by full native-plan reconstruction.
The App generates music-desk textures from the selected written score. The exporter does not generate or copy pre-rendered score images.

The experiment directory (not the App bundle) contains each `benchmark.json`, which records all logical/physical notes, complete duration, pedal and
expanded measure counts, pitch range, and common event-ID-based windows for chords,
octaves, held-note overlap, register changes and adjacent onsets. The stage receipt
is recorded separately from musical identities. A finger-order reversal is only a
discrete study candidate. A rolled chord's very short interval must not be presented
as a sustained playing-speed requirement or a difficulty rating.

The generator never overwrites source resources. Review the output, then copy
accepted per-song recital directories back into their matching music directories.
Retain the reviewed Satie candidate. Refresh the Xcode file lists with:

```sh
python3 Tools/Build/install-recital-music.py --source-root "$PWD" --write-xcode-inputs
```

The build scans the actual score directories, assembles the runtime catalog and
manifests, and excludes local research from Release. Xcode uses the generated
input/output lists for its sandbox. No separate repertoire registry is required.

```sh
python3 Tools/Build/test-install-recital-music.py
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

## Register a research motion candidate

Generate `research-local-trs/v1` against the selected physical stage and exact
musical archive. Declare the shared interpolation contract
`anatomical-parent-offset/slerp-local-rotation/linear-morph`; older labels are rejected.
Include the complete joint and morph binding, true source time knots, and all
frames for the declared interval. The native generator, research player and
complete-motion player use `RecitalPoseSampling` for the same samples. Keep the
source identity and known limitations; do not retarget old motion by replacing hashes.
The actual Rain import binding and its capture/export procedure are owned by
[Performer authoring](../Performer/README.md#rain-研究绑定).

The native research entry is
`RecitalNativeMotionGenerationTests.actualRainNativeGeneration` in the Debug
`stage-rain-research.json` configuration. Its test-host environment uses
`HAPPYPIANIST_RAIN_MOTION_MODE` (`probe` or `generate`),
`HAPPYPIANIST_RAIN_MOTION_ITERATIONS` and `HAPPYPIANIST_RAIN_MOTION_OUTPUT`.
The driver resolves the unique installed catalog entry whose manifest is
`SeedScores/R1Reference/manifest.json`; it does not assume an installed piece ID.
Use the build and test-host recipe in [testing](../../docs/testing.md).
A probe records actual binding, solver and decoded-pose measurements without
publishing a performance. The rest-contract diagnostic is also never a performance.
Entry-rejected samples and samples marked `noAcceptedUpdate` remain diagnostics.
Only eligible, adjacent original-grid samples can form a candidate; missing or
rejected samples split the candidate range. Keep the report and incremental
checkpoint with the output so interrupted work and uncomputed times stay explicit.

Place the result inside the corresponding music directory's `motions/<version>/`
and use [the registration and playback guide](../../Resources/Music/README.md#研究动作版本).
Native Debug playback verifies binding and coverage; this does not replace the
formal complete-motion quality gate.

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

New planner source fingerprints include the actual ScorePerformance value
files alongside the independent PianoPerformance implementation. The fingering probe captures
both the planner and its shared fingering values in the same input snapshot.
Moving a source owner changes the newly computed source fingerprint; historical
reports and candidates retain their original identities. Plan/configuration wire
identities are unchanged by this module migration.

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
