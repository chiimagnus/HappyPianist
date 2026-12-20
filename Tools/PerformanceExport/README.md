# Native performance export

This offline developer tool uses MusicXML, ScorePreparation, ScorePerformance and PianoPerformance.
It exports shared musical facts for native R1 candidates and archives.
It does not add a macOS application target.
Run the commands below from the repository root.
The explicit macOS 15 triple belongs to this tool. See [Testing](../../docs/testing.md) for current app and package validation.

A complete native music plan, an actual native motion candidate, and same-version full-performance review are separate requirements. A successful export does not promote a file into the product.

## One authoritative performance

The offline entry point reads the source once, checks typed source eligibility,
and uses ScorePreparation to select and expand the score.
It passes neutral hand inputs to PianoHandRouter, builds the unique
`ScorePerformancePlan`, and applies PianoPerformancePlanPreparation with the
recorded keyboard and planning configuration. Only then does it associate the
prepared written facts with the actual performance occurrences.
Static preparation has no dependency on the planning engine.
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
These R1 export paths also reject an explicit release offset on a note that
starts or continues a tie,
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

Use the exact MusicXML/MXL edition intended for playback. Editorial tempo, pedal
or release directions do not become markings in an earlier source edition.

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
The shared `RecitalAssets.RecitalStageConfiguration` validates the configuration;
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

Native recital candidate export requires the R1 profile. Generic
`.referencePlayback` and `generic-score-v1` remain independent score interpretation
capabilities, not alternate recital archive generation routes.
The R1 profile shortens only eligible same-key zero-gap repeats in the
native plan after tie processing, including shared unison attack groups.
It retains written ticks and adds interpretation provenance with the original and performed off ticks.
A sounding tie across voices or staves still holds one note when its two source
endpoints form a unique written tie and meet in the current traversal. A
change of voice is not a retrigger and does not require a pedal.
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
wrist-speed measurement.

An ordinary rest without a written rhythmic shape advances playback by its
declared positive duration; no rest glyph is inferred. Unresolved source
interpretation or failed mechanical checks produce no candidate.

## Export a recital version

Keep the original MusicXML/MXL score and one `.hpperformance` file.
The performance file holds the title and the exact native plan text. The plan
binds the score and geometry, lead-in, fingering, and playback clock.
See the [recital file contract](../../docs/configuration.md#音乐与空间归档);
there is no manifest or separate motion file to distribute.

```sh
swift run --package-path Tools/PerformanceExport \
  --triple arm64-apple-macosx15.0 PerformanceExport \
  --recital-performance /path/to/source.musicxml /tmp/title.hpperformance
```

The default stage is Rain. Use `--title` to label this version and `--motion`
to include an already reviewed version 2 research track for the same score,
plan and stage. The exporter does not alter the motion or certify its quality.
A research clip does not shorten the music. For different native planning
parameters, pass `--planning-configuration`; for a selected stage, pass
`--stage-configuration` and `--stage-asset-root`.

For a fingering-and-damper rendition, use
`--damper-interpretation joint-fingering-pedal-v2` instead of `--motion`.
Either hand can activate the same permitted window; a shared window produces one press and one release.
Compare a reference and a joint plan against the same score. Written fingerings, authored pedals,
mechanical key timing and velocity stay unchanged. Zero predicted pedal intervals is valid.
Regenerate older joint renditions from the original score; ordinary non-joint files are unchanged.

Raw `--recital-plan <score> <plan.json>` and the separate optional
`--research-projection <projection.json>` are for analysis, not import.
All outputs must be new and private, outside the repository or within
its `.build` directory.

## Batch prepare external studies

Pass the original scores. No pre-generated plan, manifest or seconds file is needed.

```sh
python3 Tools/PerformanceExport/prepare_recital_assets.py \
  --binary "$HP_EXPORT_BINARY" --output .build/recital-study-review \
  /path/to/first.musicxml /path/to/second.mxl
```

Each completed `<piece>/recital/` contains only the unchanged score and its
`.hpperformance` file. Diagnostic logs and `benchmark.json` stay outside that pair.
A score that fails to plan is reported without stopping the other scores.

The optional comparison windows in `benchmark.json` are defined by real
mechanical attack and release boundaries. They select representative chords,
octaves, held-note overlaps, same-hand restrikes, key-edge transfers, and
one-hand rests during the other hand's play. Replay all events inside a window.
The report is neither verified motion nor a playing-speed requirement.

## Play an external motion candidate

Generate `research-local-trs/v2` against the selected physical stage and exact
score and plan. For Hand-thesia, use the same separate `--research-projection`
for the comparison and retargeting. Pass it to the retargeter with
`--projection` and the matching `.hpperformance` file with `--recital`.
Declare the shared interpolation contract
`anatomical-parent-offset/slerp-anatomical-local-rotation/linear-morph`; older labels are rejected.
Include the complete joint and morph binding, true source time knots, and all
frames for the declared interval. The native generator, research player and
complete-motion player use `RecitalPoseSampling` for the same samples. Keep the
source identity and known limitations; do not retarget old motion by replacing hashes.
The actual Rain import binding and its capture/export procedure are owned by
[Performer authoring](../Performer/README.md#rain-研究绑定).

Both App hosts and the native research tests use the same shared event generator and
publication checks. Tests additionally retain frozen diagnostic replay and the bounded experiment entry.
Use the [native research runbook](../Testing/rain-research.md) for the Debug
Host entry, catalog selection, event generation, and frozen diagnostic replay.
Generation fits joint targets in the full musical context and audits the requested
window. A clip must contain a complete note and pass both the native and
serialized geometric checks, including shared-sampler midpoints. A passing test with
no clips is not a playable candidate.

Use `--motion` to include the reviewed track in a new `.hpperformance` file,
then import that rendition alongside the corresponding score. Native import
verifies binding and coverage; it does not certify an entire recital.

## Native decisions and read-only diagnostics

`--source-candidate` is an offline projection of the native plan's physical
strokes and gates, not an input to `--recital-plan`. Both commands use the same
planner and do not reassign fingers or adjust releases during projection.

`sourceHandAssignment` retains the physical owner's hand before joint selection,
identified by `handSourceEventID`; the raw logical assignments remain in
`logicalNotes`. `performanceHandAssignment`, the selected `finger` and
`handAssignmentReason` record the engine decision separately. Candidate receipts
retain source/keyboard/planner identities and record `motionEvidenceInvalidation`.
Changing a decision requires a fresh native plan and complete motion evidence.

The read-only `--fingering-probe frozen.json report.json` remains available for
planner comparisons. It does not verify source MusicXML and cannot produce
a publishable performance or actual motion evidence.
The old hand-allocation and release/gate initialization commands are retired;
historical outputs are not valid inputs to native archive generation.

New planner source fingerprints include the actual ScorePerformance value
files alongside the independent PianoPerformance implementation. The fingering probe captures
both the planner and its shared fingering values in the same input snapshot.
Moving a source owner changes the newly computed source fingerprint; historical
reports and candidates retain their original identities. Plan/configuration wire
identities are unchanged by this module migration.

## Native motion boundary

The former TypeScript/Three.js solver, wrist snapshot commands and their output formats were retired together. Their implementation and research fixtures remain recoverable in Git at `b6531d27`. They are not inputs or acceptance gates for new native candidates.

The Swift commands above validate musical facts, physical key ownership, hand/finger selection and discrete timing.
They do not prove fingertip contact or continuous movement. See [native performance acceptance](../../docs/testing.md#r1-quality).

## Verify the tool contract

```sh
swift build --package-path Tools/PerformanceExport --triple arm64-apple-macosx15.0
HP_EXPORT_BIN="$(swift build --package-path Tools/PerformanceExport \
  --triple arm64-apple-macosx15.0 --show-bin-path)/PerformanceExport"
python3 Tools/PerformanceExport/test_recital_plan.py "$HP_EXPORT_BIN"
python3 Tools/PerformanceExport/test_recital_benchmark.py
python3 Tools/PerformanceExport/test_stage_selection.py "$HP_EXPORT_BIN"
```

The suite runs the real Swift executable against synthetic MusicXML and exact source/keyboard identities. It checks complete canonical ownership, protected output paths and reproducible plan reconstruction without a bundled repertoire.
