# Native performance export

Use this offline tool to produce a native `.hpperformance` from the exact MusicXML/MXL edition you want to hear. Run the commands from the repository root. The macOS 15 triple is for this tool, not the app.

## Export a recital version

Keep the original score and one performance file per version. Use a new output path outside the repository or inside `.build`; the tool does not overwrite a file.

```sh
swift run --package-path Tools/PerformanceExport \
  --triple arm64-apple-macosx15.0 PerformanceExport \
  --recital-performance /path/to/source.musicxml /tmp/title.hpperformance
```

Rain is the default stage. Add `--title` to label the version, then put the `.hpperformance` next to the matching score in the [connected score folder](../../docs/configuration.md#曲谱资源库). No manifest or second motion file is needed.

| Want to… | Add |
| --- | --- |
| Compare normal playback with joint fingering and sustain | `--damper-interpretation joint-fingering-pedal-v2`; export the comparison version without it, from the same source |
| Include already reviewed same-score, same-plan, same-stage motion | `--motion /path/to/verified-v2.json`; see [external motion](#play-an-external-motion-candidate) |
| Select another complete fingering decision | `--fingering-candidate 0...7` (default 0, unavailable indices rejected) or `--planning-configuration /path/to/configuration.json`, not both |
| Select a physical stage | `--stage-configuration Tools/Build/stage-rain-v4.json --stage-asset-root .`; the asset root defaults to the current directory |

Do not combine joint fingering and sustain with `--motion` or `--research-projection`. If a joint file from an older version is rejected, export it again from its unchanged score. See the [native file and planning contract](../../docs/architecture.md#r1-欣赏归档与播放).

To leave room for a hand move at one backward repeat, add `"repeatTurn": {"releasingOccurrenceID": "...", "usesSustain": true}` to the planning configuration. Use the departing note’s performed `occurrenceID` from [the source candidate](#prepare-a-private-source-candidate), not its written note ID. The export keeps the written duration, all attacks and all finger assignments; only the selected note releases earlier. Set `usesSustain` to `false` for a dry comparison. The tool rejects a different-hand arrival, insufficient move time or a pedal window that would catch another release. This option does not generate hand motion.

## Prepare a private source candidate

Use the read-only projection to explain the chosen hand, finger and physical stroke, not as an input plan. It does not alter, publish or confer rights to the source.

```sh
swift run --package-path Tools/PerformanceExport \
  --triple arm64-apple-macosx15.0 PerformanceExport \
  --source-candidate /path/to/selected-local-score.musicxml /tmp/native-candidate.json \
  --interpretation-profile r1-piano-physical-ownership-v6
```

- The title comes from the movement title, work title or filename, in that order. Only document-level composer credits describe the whole work.
- Add `--keyboard-geometry /path/to/piano-geometry.json` for a frozen keyboard, or use the stage options above. The two are mutually exclusive. The selected input bytes are checked before writing; `physicalIdentity` identifies them, not a reach or motion result.
- `logicalNotes` preserves written and performed note facts; `notes` projects the one physical stroke table. `handSourceEventID` identifies the pre-selection hand owner (`sourceHandAssignment`); `performanceHandAssignment`, `finger` and `handAssignmentReason` describe the planner decision. The receipt includes source, keyboard and planner identities and `motionEvidenceInvalidation`.
- `--recital-plan <score> <plan.json>` exports the actual plan. Add `--research-projection <projection.json>` to a plan or non-joint rendition when comparing or retargeting motion. Neither JSON file is a standalone playable version. `--fingering-probe frozen.json report.json` compares solver behavior on frozen inputs but does not verify a score or generate motion.

### Source and timing boundaries

MusicXML and MXL use the same typed reader (partwise/timewise, UTF-8/UTF-16). Original container bytes identify MXL; changing edition, expression markings or timing is not a relabel. After typed parsing, native recital export rejects a tie or tied `time-only` declaration anywhere in the recognized source, or an explicit release offset before the final note of a tie. These are unsupported native playback cases, not invalid MusicXML.

The physical plan, not an exporter or audio override, owns the key clock. `physicalRelease` is the physical off with lead-in; `soundOff` may be later with sustain. At equal ticks note-off precedes CC64. Neither a preserved tail nor a tool-only early release constitutes a valid physical key action. The current profile may rearm a covered same-key repeat, subject to source and owner constraints; old profiles are not v6 aliases. See the [planning package](../../Packages/PianoPerformance/README.md) for relative timing and the [architecture](../../docs/architecture.md#r1-欣赏归档与播放) for shared ownership.

## Batch prepare external studies

Pass the original scores; no pre-generated plan or manifest is needed.

```sh
python3 Tools/PerformanceExport/prepare_recital_assets.py \
  --binary "$HP_EXPORT_BINARY" --output .build/recital-study-review \
  /path/to/first.musicxml /path/to/second.mxl
```

Each successful `<piece>/recital/` contains the unchanged score and its `.hpperformance`. A failed score is reported without aborting the others. Logs and `benchmark.json` stay outside the pair. Optional comparison windows use real mechanical event times and must include all events in each window; the report is not verified motion.

## Play an external motion candidate

Prepare `research-local-trs/v2` from the exact native plan and stage. For Hand-thesia retargeting, pass the same comparison JSON with `--projection` and its matching `.hpperformance` with `--recital`. The track needs true source time knots, all frames in its declared interval, and the full joint and morph binding. Use the [runtime interpolation contract](../../docs/configuration.md#原生空间动作合同) and [Rain import binding](../Performer/README.md#rain-研究绑定), not modified identity hashes.

Follow the [research runbook](../Testing/rain-research.md) to generate and review a native candidate. Package the reviewed track with `--motion` as above. A candidate clip can drive the character only within its declared range; the complete music continues. Matching file identities and valid playback are not [whole-performance acceptance](../../docs/testing.md#r1-quality).

## Verify the tool contract

```sh
swift build --package-path Tools/PerformanceExport --triple arm64-apple-macosx15.0
HP_EXPORT_BIN="$(swift build --package-path Tools/PerformanceExport \
  --triple arm64-apple-macosx15.0 --show-bin-path)/PerformanceExport"
python3 Tools/PerformanceExport/test_recital_plan.py "$HP_EXPORT_BIN"
python3 Tools/PerformanceExport/test_recital_benchmark.py
python3 Tools/PerformanceExport/test_stage_selection.py "$HP_EXPORT_BIN"
```

The tests exercise the executable with synthetic scores: ownership, immutable source and keyboard identities, private output and reconstruction. They do not certify a character performance.
