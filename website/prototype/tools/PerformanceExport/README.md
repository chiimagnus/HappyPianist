# Native performance export

This offline developer tool uses the existing MusicXML and Practice modules.
It exports shared musical facts for browser validation and native R1 archives.
It does not add a macOS application target.
Run the commands below from `website/prototype`.
The explicit macOS 15 triple belongs to this tool; native tests still use the
visionOS Simulator package suite in [docs/testing.md](../../../../docs/testing.md).

The current R1 planning contract is schema 4 / `wrist-quintic/v3`.
A complete native performance, independent mechanical event witnesses, a matching
runtime clip and an actual whole-performance review are separate requirements.
A successful export does not promote a file into the product.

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
The browser and Python check the version and logical/physical references; they do
not create another musical interpretation.

For mechanical schema 4, `release == physicalRelease == nativeRelease + leadInSeconds`.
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
An exporter-only shortened physical release cannot become a schema 4 planning input,
even when a legacy sustain calculation would preserve the audible duration.

The source edition matters. The original Satie MusicXML contains no pedal events;
the existing `performance.musicxml` is an explicitly edited performance edition.
Its pedal/tempo/release edits are documented in [scores/README.md](../../scores/README.md).
Those edits must not be described as markings in the original score.
The generated edition keeps internal editorial labels in hidden `other-direction`
elements; they are not visible performance instructions. Declared dynamics remain
musical markings, and copyright credits follow MusicXML identification order.
Current diagnostic candidates with further exporter-only release changes remain diagnostic.

## Prepare a private source candidate

Use a new output path outside the prototype. This command does not copy a local
score into tracked or public files, grant redistribution rights, or replace an existing file.
The candidate title uses the document's movement title, then its work title,
then the source filename when both are absent. Explicit document-level composer
credits are retained in source order; part-level credits do not become the whole
score's composer. Filtering and repeat expansion retain this header metadata.

```sh
swift run --package-path tools/PerformanceExport \
  --triple arm64-apple-macosx15.0 PerformanceExport \
  --source-candidate "/path/to/selected-local-score.musicxml" \
  /tmp/happypianist-native-candidate.json \
  --interpretation-profile r1-piano-physical-ownership-v6
```

To use a frozen keyboard candidate, append `--keyboard-geometry /path/to/piano-geometry.json`.
The selected bytes drive the complete hand/finger plan and its recorded keyboard hash;
the tool rechecks those bytes before writing. Omitting this option uses the current
prototype geometry. The selected geometry and the source score remain unchanged.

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
swift run --package-path tools/PerformanceExport \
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
The native archive uses manifest version 2 with a required keyboard file/hash;
`RecitalArchiveLoader` repeats the same source, geometry and configuration reconstruction.
The output must be a new private file outside the repository or within its
`.build` directory. Existing files, input aliases and other repository paths,
including native and browser resources, are rejected.

A plan archive is not motion or performance acceptance.
An unaccepted candidate remains an unaccepted candidate after serialization.
The command neither rewrites performance metadata nor creates another round
of wrist evidence or musical interpretation.

## Replan actual hands or initialize mechanical gates

The existing comparison command checks the selected MusicXML against every frozen
occurrence before replanning. Unsupported JSON fields are rejected.

```sh
HP_CANDIDATE_DIR="$(mktemp -d /tmp/happypianist-mechanical-candidate.XXXXXX)"
swift run --package-path tools/PerformanceExport \
  --triple arm64-apple-macosx15.0 PerformanceExport \
  --hand-allocation-probe \
  "/path/to/the-exact-source.musicxml" /tmp/happypianist-native-candidate.json \
  public/assets/r1/piano-geometry.json \
  "$HP_CANDIDATE_DIR/candidate.json" "$HP_CANDIDATE_DIR/report.json" \
  --hand-policy native-source/v1 --initialize-mechanical-gates
```

For current R1 candidates, `--initialize-mechanical-gates` checks the Core-owned
gates and selected hands/fingers without replacing them.
Generic diagnostic candidates use the same mechanical helper while retaining
native and physical releases. The report is discrete planning evidence only;
it cannot make a legacy exporter-shortened off eligible for schema 4.

Current `performanceSchemaVersion: 2` accepts only `native-source/v1`:
changing its physical hand ownership requires rebuilding the Core plan.
Legacy release initialization and wrist schema 3 cannot rewrite canonical strokes.

For generic legacy diagnostics, `wide-chord-highest-note/v1` considers left-hand chords with at
least three simultaneous attacks and a span wider than an octave.
It can move the unique highest pitch to the right hand only when explicit source,
user or teacher instructions permit it, the maximum span strictly decreases at
affected boundaries, and full native planning/occupancy checks pass.
The comparison default remains this named wide-chord policy; formal export always
requires an explicit policy.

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

## Measure all independent mechanical events

Use the complete performance and both hands, without time/hand filters.

```sh
node tools/r1-assets/review-motion.ts --prepare --endpoints-only \
  --piece-file="$HP_CANDIDATE_DIR/candidate.json" \
  --clip="$HP_CANDIDATE_DIR/recital-motion.json"
node tools/r1-assets/review-motion.ts \
  --review-endpoints="$HP_CANDIDATE_DIR/recital-motion.json.endpoints.json" \
  --piece-file="$HP_CANDIDATE_DIR/candidate.json" \
  --report="$HP_CANDIDATE_DIR/endpoint-review.json"
python3 tools/prepare_transfers.py "$HP_CANDIDATE_DIR/endpoint-review.json" \
  --piece-file "$HP_CANDIDATE_DIR/candidate.json" \
  --endpoint-file "$HP_CANDIDATE_DIR/recital-motion.json.endpoints.json" \
  --output "$HP_CANDIDATE_DIR/wrist-transfers.json"
```

In endpoint mode, `--clip` is an output stem; the checkpoint is not a runtime clip.
The formal report must be `kind: endpoints`, with
`endpointValidation.kind: actual-glb-mechanical-events` and
`scope: paired-planned-wrists`.
`eventMotionFailures` must be present and empty. Row-level checks remain mandatory;
a summary pass flag cannot replace them.

Every occurrence contributes four independent boundaries:

| Event | Time | Required key depth |
| --- | --- | --- |
| `attack-start` | `attackStart` | 0 |
| `attack-end` | `time` | 1 |
| `release-start` | `release` | 1 |
| `release-end` | `releaseEnd` | 0 |

Events at the same time are merged per hand.
`occupiedIDs` uses the half-open mechanical interval;
`contactIDs` additionally retains every occurrence releasing at that instant.
Held contacts remain present while another finger attacks or releases.
Other active contacts use their actual quintic key depth at that event.

A same-finger/same-key release-end and attack-start can share one zero-depth
geometric witness carrying two occurrence IDs. A same-finger change to another
key in zero time is rejected.
A hand with no notes still has an actually checked rest sample at time zero.

Schema 4 tracks contain `samples` with `time`, `events`, `occupiedIDs`,
`contactIDs`, actual `position` / `rotation`, 25 `fingerParameters`, and
per-occurrence `contacts: [{id, midi, finger, depth}]`.
The reviewer checks those parameters against actual local finger quaternions
before emitting them. A release-end pose is its independently solved and replayed
pose, not a copy or reversal of an earlier attack pose.

Python checks all actual surface rows and exact input identities.
Swift independently rechecks the complete event sets, contact depths, resource
occupancy and segment budgets before native re-export.
The cap/skin/penetration tolerance is 0.5 mm; wrist residual is 0.05 mm.
Unresolved surface triangles, finger intersections, partial/opposite-bind evidence,
wrong source bytes, stale code or changed assets block the snapshot.

Recorded paths are provenance. Explicit performance and endpoint files supply
the bytes; a copied report can be rebuilt after its original paths disappear.
Every captured code/asset hash must still match the current checkout.
Schema 4 also requires the shared actual-triangle evaluator
`src/scene/handSelfContact.ts` and complete material-primitive collection
`src/scene/handSurfaces.ts`. The latter delegates each original skinned mesh's
bind matrices and palette, while preserving original pad-local contact indices.
Older evidence without either captured identity must be regenerated;
adding a current hash cannot establish what an earlier run used.
This requirement belongs to the offline export tool, not the native device runtime.
Historical schema 3 and recorded frames retain their actual captured source sets.
Candidate evidence needs a new output path and cannot replace inputs or production constraints.

## Check the actual event interpolation budget

Between two event samples, interpolation progress is quintic, with derivative
peak 1.875. The budget includes the maximum supported playback rate, 1.25×.

A segment with occupied contacts has no free-hand lift.
Only an empty open interval uses `h = min(0.028, 0.15*d)` and the actual
`h*sin²(pi*u)` vertical lift, where `u` is quintic progress.
Its translation derivative bound is
`hypot(dx, dz, abs(dy) + pi*h)`.

The required interval is the maximum of:

- `1.875 * 1.25 * translationBound / 2.5`;
- `1.875 * 1.25 * actualQuaternionInterpolationTravel / 6`;
- `1.875 * 1.25 * maximumFingerJointTravel / 12`.

Quaternion travel follows the actual Three nlerp/slerp derivative, including
tolerated input norm error; a shortest-angle approximation is insufficient.
Finger travel follows the actual local Rz·Ry·Rx path and the thumb's moving
abduction clamp, split at its transitions. All five fingers are included.
The 2.5 m/s, 6 rad/s and 12 rad/s values are explicit engineering gates.
There is no extra legacy 45 ms free-air reservation after the actual release-end.

## Regenerate the performance and check its fixed point

```sh
swift run --package-path tools/PerformanceExport \
  --triple arm64-apple-macosx15.0 PerformanceExport \
  "/path/to/the-exact-source.musicxml" \
  "$HP_CANDIDATE_DIR/regenerated.json" "$HP_CANDIDATE_DIR/wrist-transfers.json" \
  --performance-input "$HP_CANDIDATE_DIR/candidate.json" \
  --hand-policy native-source/v1
```

Schema 4 reconstructs the selected native plan, verifies source facts and the
unique native release, replans the full mechanical occupancy, and rejects any
changed measured hand, finger or gate. It does not rewrite off times to satisfy
wrist geometry. A changed interpretation must produce a new native plan and fresh
evidence.

Replace the output argument with `--check-only` to perform the same validation
without writing JSON. This avoids a provenance-only export loop.
Outputs cannot replace source MusicXML, the frozen performance, wrist evidence,
captured code/assets or the production performance, including through file aliases.

After export, prepare a new full runtime clip against those exact output bytes,
then check actual continuous skin contact/collisions, wrist and finger speed,
whole-body motion, both viewing directions and the complete audible performance.
Runtime frames use their actual interpolation/projection behavior; the reviewer
labels their event geometry `actual-runtime-mechanical-events`.
That report is full-motion evidence and is rejected as an input to the quintic
native wrist planning snapshot. Neither endpoint nor runtime evidence alone is
a whole-performance acceptance.

The baker keeps a finite set of existing endpoint proposals: the supplied input
and feasible attempts already produced by the solver. If the selected pose or its
continuous connection fails, another proposal must pass fresh complete-skin
inspection, both adjacent event budgets and the entire recovered segment before
it replaces that pose. Failed proposals restore the pose, nodes, budgets and
sampling times. Continuous and paired alternatives preserve all six planned wrist
parameters; changing a wrist requires joint body and opposite-hand replanning.
Candidate records in diagnostic checkpoints are proposals, never reusable pass flags.
The final paired runtime check measures canonical skin/FK agreement again against
the currently selected poses. Mechanical event times, note identities, source
fingers and all acceptance thresholds remain unchanged.

## Historical v2 diagnostics

The schema 3 / `wrist-quintic/v2` reader and historical regression fixtures remain
for existing data. They are not upgraded to schema 4.
Their up/down grouping, inverse release and fixed 35/45 ms timing cannot establish
independent release motion or held-plus-new contact behavior.

Legacy `--initialize-release` and `--release-wrists` diagnostics retain their
old sustain-covered physical-release calculations.
Explicit mechanical gates cannot be overwritten by those helpers.
A diagnostic candidate containing exporter-only shortened releases is blocked by
both schema 4 snapshot and native export, even if its old discrete tests pass.

## Verify the tool contract

```sh
swift build --package-path tools/PerformanceExport --triple arm64-apple-macosx15.0
HP_EXPORT_BIN="$(swift build --package-path tools/PerformanceExport \
  --triple arm64-apple-macosx15.0 --show-bin-path)/PerformanceExport"
python3 tools/PerformanceExport/test_mechanical_contracts.py "$HP_EXPORT_BIN"
```

This suite includes the existing export contracts and the new schema 4 cases.
It executes the real native executable and Python snapshot CLI in temporary
directories. Success fixtures use a complete authored three-measure piano score
with both staves, wide chords, held melody, pedal and repeat structure.
The current native CLI generates its plan, timing and fingers; the legacy v2 tests
omit only its optional mechanical gate fields. Source variants are regenerated
from their exact MusicXML, without editing native offs or inventing fingers.
A separate regression requires the unchanged historical 469-note Satie snapshot
to be rejected after the cross-measure tie correction; it is no longer used as a
success baseline. No private local score is copied into the fixture.
The suite covers source/profile/gate preservation, explicit zero release,
long scores, copied evidence, protected outputs, full independent events,
held and shared-boundary contacts, missing/stale evidence, unique native off,
free lift, wrist/finger limits, thumb-clamp transitions and actual Three
interpolation with non-unit quaternion inputs.
Synthetic geometry in these tests is expressly a contract fixture; it is never
motion, sound or performance acceptance evidence.
