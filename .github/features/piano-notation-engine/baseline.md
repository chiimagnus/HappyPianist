# P0 重构基线与迁移清单

源代码基线 `ac61b6a21e291e53444bcb39316f7b4c9de7a090`；并行 R1 提交 `e3ee051a` 只涉及 dex-retargeting 研究文档。现有 Notation / Practice / MusicXML 边界来自 `e2fa8e24`、`ca4ffdff`，必须保留 `1fd86624` 的严格时值及 `fbf87631` 的固定谱头行为，不恢复此前兜底或滚动遮盖。

## 实际入口和所有者

- 导入：Library 的事务持有文件/曲目身份；`MusicXMLParser.parse` 读取 XML、MXL、partwise/timewise → 原始 `MusicXMLScore`；选择/归并/过滤由 `PracticePreparationService.prepare` 显式执行。谱面事实不能由播放结果反推。
- 准备：归并 → 选择 logical instrument/structural part → written/performed order → hand routing、timing、tempo、pedal、velocity → `ScorePerformancePlanBuilder` → 物理计划验证/可选 joint planner → steps/guides/notation projection。Plan、revision、物理击键、时间与控制器仍由 Practice 持有；显示仅消费同源只读派生。
- 呈现：`PracticeStepView`、`RecitalNotationView` → `GrandStaffNotationView` → presentation/preparation → layout/viewport/chord/spacing → renderer。当前 layout 使用 `MusicXMLMeasureSpan`、`MusicXMLTempoMap.ticksPerQuarter`、MusicXML 标记；renderer 只需要 `PracticeHandMode.focusedHand`，不是练习状态机。
- 播放与文件：`AutoplayPerformanceTimeline.build` → `PlaybackSequenceBuilder` → `PracticeSequencerSequenceBuilder`（schedule 与 output approximations）→ AudioToolbox SMF；`RecordingTakeSequenceAdapter` / `RecordingMIDIExportService` 共享后半段，App 的 `MIDIFileDocument` 仅负责文档分享。实时 MIDI 的 CoreMIDI 端口、消息和 host time 是另一个职责。
- R1：`RecitalArchiveLoader` 校验同版 score/performance/plan/keyboard/audio；`RecitalReferenceTests` 核对真实归档、88 键、音频及 overlay。离线 `PerformanceExport --recital-plan` 用同一 Practice 准备链及冻结 geometry 复核 plan，不把接触求解移入记谱。

## 文件迁移清单（基线相对路径）

所有旧文件在 `Packages/HappyPianistCore/Sources/`，除明确注明。选择最小 target，以下是所有权决策，未完成迁移不得将新目录计为交付。

| 目标 | 迁移 / 保留 |
| --- | --- |
| MusicCore（P0-T2） | `MusicXMLWrittenPitch.swift`、`MusicXMLMeter.swift`、`MusicXMLAttributeTimeline.swift`、`MusicXMLSourceIdentity.swift`、`MusicXMLDirectionIdentity.swift`、`MusicXMLFingering.swift` 的中立值类型；从 `MusicXMLModels.swift` 分离 scope、meter/key/clef events、measure span、articulation/arpeggiation、tie/slur/tuplet、stem/beam、note type/written rhythm/time modification；`MusicXMLPitchTransform.swift` 的 octave-shift kind；`MusicXMLPerformanceNotation.swift` 的音乐标记与来源身份（score extension 仍留格式层）；`MusicXMLPerformedOrder.swift` 的 occurrence identity、`MusicXMLPracticeContracts.swift` 的 hand/measure identity/tempo event；`ScorePerformancePlan.swift` 的共同 event identity 和 written pitch（同义音高值合并时保留原 Codable 字段与构造行为）；从 `ScoreNotationProjection.swift` 分离不可变书写事实与 occurrence/overlay 输入，保留依赖 MusicXML/plan 的适配算法在产品。共享既有 3840 ticks/quarter 约定，不让排版导入 tempo 算法。格式原始 token/未知值可保留为来源事实，不能让中立 package 执行 XML 解析或产品决策。 |
| MusicXML（P0-T5） | `Parser/` 8 文件、`MXLReader.swift`、`MusicXMLImportSafety.swift`、`MusicXMLTimewiseConverter.swift`、`MusicXMLDirectionOffsetResolver.swift`、`MusicXMLPartMetadata.swift`、`MusicXMLModels.swift` 保留的源文档/事件、`MusicXMLPerformanceNotation.swift` 源文档查询、`MusicXMLPitchTransform.swift` 原始格式事件、`MusicXMLControllerValue.swift` 的原始百分比/MIDI 映射、`MusicXMLLogicalInstrument.swift` 现存元数据合同、`MusicXMLPerformedOrder.swift` 的结构结果、`MusicXMLStructureExpander.swift`、`MusicXMLScore+PartFiltering.swift`（纯值变换）。解析保持独立，不默认选择钢琴或生成实际演奏。 |
| Practice（P0-T5） | `MusicXMLPracticePartSelector.swift`、`MusicXMLPianoGrandStaffNormalizer.swift`、`MusicXMLHandRouter.swift`、`MusicXMLInterpretationProfile.swift`、`MusicXMLPlaybackDefaults.swift`、`MusicXMLDynamicCurve.swift`、`MusicXMLFermataTimeline.swift`、`MusicXMLOrnamentScheduler.swift`、`MusicXMLPedalTimeline.swift`、`MusicXMLTempoMap.swift`、`MusicXMLVelocityResolver.swift`、`MusicXMLWordsSemanticsInterpreter.swift`、`ScoreTimingSchedule.swift`、`ScoreTimingScheduleBuilder.swift` 属于上层准备及演奏解释；`MusicXMLImportModels.swift` 的 ImportedMusicXMLFile 为产品文件生命周期（由 Practice/Library 现有合同接入，不反向依赖 Library）。检查调用与 internal API 后再确定上层最少 target，不复制解释引擎。其余 92 个 Practice 文件中非共同值类型与实际物理/运行/练习状态维持现有所有权。 |
| MIDIFile（P0-T3） | 从 `Practice/Runtime/Playback/PracticeSequencerSequenceBuilder.swift` 抽出实际 SMF 编码和必要原始事件值；调用方保留时间映射、输出能力、同时间排序、近似合同；现有播放、Take 通过同一 API。没有 reader 或额外平台 wrapper 空壳。 |
| MIDI / MIDIIO（P0-T6） | `CoreMIDIInputEventSourceService.swift`、`CoreMIDIOutputService.swift`、`CoreMIDIUtilities.swift`、`MIDI1InputEvent.swift`、`MIDI2InputEvent.swift`、`MIDIAsyncStreamBroadcaster.swift`、`MIDIHostTimeConverter.swift`、`MIDIInputEndpoint.swift`、`MIDIInputEventSource.swift`、`MIDIInputSource.swift`、`MIDIRefreshDebouncer.swift`、`PerformanceSourceTimestamp.swift`、`PianoOutputMetrics.swift` 是设备及通用度量候选；`DiagnosticsReporting+OutputMetrics.swift` 与 service 的持久化策略移到实际产品装配。以设备 API、依赖和测试确定独立包是否成立。 |
| PianoNotation（P0-T4） | `Notation/` 全 11 个文件：GrandStaffChordLayoutService、GrandStaffEngravingMetrics、GrandStaffGlyphToken、GrandStaffHorizontalSpacingService、GrandStaffNotationLayoutService、GrandStaffNotationModels、GrandStaffNotationPresentation、GrandStaffNotationPresentationViewModel、GrandStaffNotationRenderer、GrandStaffNotationView、GrandStaffNotationViewportLayoutService；只依赖 MusicCore 与系统绘制能力。手别显示接收可选 focused hand 值，设置、文案、持久化保留 Practice。独立静态输入不要求演奏事件。 |
| 产品与资源 | `HappyPianistCore/Package.swift`、App Xcode 的 MusicXML/MIDI/Notation/Practice/Library product references、Roamer 工程的主工程 App 引用、离线工具 manifest/import 同步。Bravura 从 AVP Fonts/Info.plist 迁至记谱包；测试资源由实际所有者维护，跨包真实集成测试保留产品侧。 |

## 依赖与资源基线

- 实际 Core graph：Notation → MusicXML + Practice；Practice → MusicXML + MIDI + Diagnostics + CPianoContactQP；MIDI → Diagnostics；Library → Diagnostics + MusicXML + Practice；MusicXML、Diagnostics 各依赖同一 ZIPFoundation。四个 MusicXML package tests、十个 Notation test/support 文件、四个 MIDI test 文件及其 Host 消费者随迁移核查。32 个现有公共 fixture 文件原始 hash 见研究回执，不复制原始曲谱。
- SwiftPM/Xcode 图解析成功，ZIPFoundation 仅一个 package identity；Core/App lock 0.9.20，离线工具自身锁定 0.9.21。拆包不能无故刷新锁；独立包解析与链接仍须分别验收。
- 字体 Bravura 1.392，内嵌 Steinberg Media Technologies GmbH 2021 版权及 SIL OFL 1.1 全文、Reserved Font Name Bravura。迁移不改字体 bytes，保留许可及署名；字体不得单独出售，正式发布前再核查依赖/资源授权。现有 R1 公开示例附 CC-BY-3.0 文本；四首私有输入不提交、不随独立包分发。其余定向 fixture 保留原许可及来源，不推定全部适合对外分发。
- SDK：Xcode 27.2 (27B5038j)，Swift 6.4.2，visionOS 27.2 (24N5114a)，专用 Simulator 0B89458B-3AE4-4F71-B72D-22EBD1E1BF39；最低部署声明未改。macOS 仅验证现存离线 CLI，不扩大 App 支持范围。

## 冻结验证

- `HappyPianistCore-Package` 全量：593 tests passed、0 failed、0 skipped；943 expanded runs。NotationFidelity 源事实、字形、geometry/layout golden 已通过。
- 离线工具按原 README 的 `swift build --package-path website/prototype/tools/PerformanceExport --triple arm64-apple-macosx15.0` 构建，`--recital-plan` 在独立 .build 输出新文件；455 logical notes，SHA-256 `23f2e8f49e04d591c530c318fd6f959ea45c3a3507187c54533ffd37f3b0def6` 与 R1 原 plan 逐字节一致（cmp exit 0）。未指定 triple 的原有默认 macOS 12 编译失败；按已有工具合同重试，不改部署声明。
- App Host 全量：1161 passed、2 failed、19 skipped（1182 项，exit 65）；五首真实曲目探针通过，书写/参考演奏各五组计划与 MIDI 指纹、各三个位置的实际渲染共 30 组，见 [冻结指纹](baseline-fingerprints.txt)。`bundledReferenceResolvesSameScoreAndRecitalAudio`、`sequenceBuilderExportsMIDISMFData`、`takeToMIDIDataIsNonEmpty`、`takeWithMultipleNotesProducesValidMIDI` 均通过。首次新增探针编译时修正了异步上下文不可直接迭代 DirectoryEnumerator 的问题；重跑已成功执行测试。
- 重构前失败：`grandStaffNotationStandardImageRendererMatchesVisualGolden`（旧 golden SHA256 `e47738571dbc50f5b781273b91e4220c73fcf4046a7ae27144c2da76ecaf411e` / ink 1000；实际 `ebe30cf43e97a39bed994fd9bb7a39db4bd09f31bada36148c537629900e66b1` / ink 975；`fbf87631` 已记录同类失败）；`incrementalAlignmentKeepsLongScoreReplayBounded`（5.266 秒 > 5 秒上限，单次运行，尚不能认定根因）。保留原断言，后续阶段复验。P0-T1 仅冻结基线，并非 P0 阶段验收通过。
- 重跑探针：在同一 visionOS 27.2 环境和五首原始输入下，使用 `TEST_RUNNER_NOTATION_BASELINE_PROBE=1 xcodebuild test -project HappyPianist.xcodeproj -scheme HappyPianistAVP -destination 'platform=visionOS Simulator,id=0B89458B-3AE4-4F71-B72D-22EBD1E1BF39,OS=27.2' -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO`，从日志提取 `^NOTATION_BASELINE(_VISUAL)?\\|` 行并按各事实与图像指纹逐项对照；私人谱面不纳入 Git。原始断言与历史指纹不随重构覆盖。

原始证据工作目录：`.build/piano-notation-engine/baseline-ac61b6a2/`；核销后在对应 feature 的 `research/` 保存必要回执、版本、失败及指纹，不归档构建缓存。真机与真实 UI 的阶段验收另按 P0 门槛执行；图片 hash 不代表专业审美验收。
