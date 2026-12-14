# P1｜以规范和真实曲谱补齐记谱语义

在 [P0](plan-p0.md) 独立记谱边界落地后，交付可逐项核对的钢琴记谱能力与专业对照基线，修复原谱信息从解析到呈现的遗漏。P2 在此基础上提升排版，不以修改音符事实换取视觉效果。

## 方案

2026-12-14 用户授权恢复专业记谱研发。第 83 批的[原始进度与 Red](research/p1-reference/PitchGestures-progress-evidence.json)为 2 个测试定义／8 参数实例、700 issues、exit 65；[第 82 批已验成果](research/p1-reference/EditorialSpans-final-evidence.json)不重复排队。第 83 批仅准备了参考、合法夹具和失败测试，尚未修改生产源码。

当前接手点：第 83 批原失败测试已按 SDK `sourceID` 映射迁接，macOS 独立 `NotationIntegrationTests` 真实复现 2 个定义／8 参数实例、700 issues、exit 1（[新 Red 回执](research/p1-reference/PitchGestures-resume-red-macos-02.json)）；未启动 App 或 Simulator。迁接测试原件保存在 `research/p1-reference/GrandStaffPitchGestureIntegrationTests-resume-red-macos-02.swift`，未将预期失败测试加入正式测试树。恢复该测试至 `Packages/HappyPianistCore/Tests/NotationIntegrationTests/` 后按同一输入完成 scoop/plop/doit/falloff 整族；不得恢复旧格式字段或放宽原断言。

当前正式链为独立 `MusicXMLParser` → 类型化 `MusicXMLScore` → `ScorePreparation` 的 `ScoreNotationProjection(sourceScore:)` 与 `associatingPerformance` → `PianoNotation` 的 `GrandStaffNotationLayoutService`、`GrandStaffNotationRenderer` 与 `GrandStaffScorePaperRenderer`。MusicXML 负责格式语义、源关联与结构；MusicCore 持有中立书写事实；ScorePreparation 显式组合与映射；PianoNotation 仅消费中立模型。以[现行模块边界](../../../docs/architecture.md#target-package-boundaries)和当前源码为准，P0 历史路径不再是实施入口；已完成的发夹及依赖门禁继续复用。

参考：[MusicXML 4.0](https://www.w3.org/2021/06/musicxml40/)、[wedge](https://www.w3.org/2021/06/musicxml40/musicxml-reference/elements/wedge/)、[SMuFL 1.3](https://www.w3.org/2019/03/smufl13/)、[MuseScore](https://github.com/musescore/MuseScore)、[LilyPond](https://lilypond.org/)、[Verovio](https://github.com/rism-digital/verovio)。外部引擎是独立对照而非绝对真值；规范、原谱与专家判断共同裁定。不开源的 Logic Pro 不作为源码依赖。

<a id="parallel-execution"></a>
## P1–P4 共用并行执行约定

以独立可交付结果为工作包，按实际依赖动态调度，不按文件数量、属性数量或固定代理人数切割。
主代理负责 Todo、范围、依赖、集成顺序和最终验收；独立子代理承担研究、实现、代码／文档修改、测试、交叉审查与获授权的原子 Git 提交。每包派发前明确父任务 ID、交付范围、基线提交、允许修改的文件／共享接口、前置条件、验收命令及证据；用中文交接。完成、失败或阻塞后立即回收结果，派发下一可执行包或补验／修复代理，不限首批人数，不因某一包等待而闲置其他独立任务。中途不随意改派目标；确需调整先完成可交接状态。只有内置子代理可用时才使用；不可用则如实说明并独立执行，不通过外部 Codex 会话替代。

- **并行写入**：优先隔离代理工作区；同一共享文件、API、fixture、golden、索引、manifest、文档或状态表在同一集成轮次只有一个写入者。能独立修改的实现可并行；共享入口的候选在隔离环境准备并由指定集成者串行接入，不能隔离时仅一名写入者，其余做研究、夹具、测试或审查。每次接入前核对最新提交、冲突与依赖，接入后重建并复跑受影响组合；禁止覆盖其他代理改动或用旧构建证明新源码。分支、远端操作和 PR 仍遵守仓库授权，不直接推 main。
- **持续执行**：用现有 `todo.toml` 记录父任务状态，当前会话 Todo List 追踪每个语义族工作包、负责者、依赖和实际回执；不另建永久看板，不把 `current_task_id` 当作唯一可并行任务。共享 Todo、7,070 上下文索引及阶段文档由指定责任者串行回写。完成独立改动即原子提交并同步所属文档；整族核销后才完成对应父任务，不以批次数或代理数量计完成度。
- **资源与验证**：可并行的规范审查、独立参考渲染、纯逻辑测试与隔离构建充分并行；按实际 CPU、内存、磁盘和工具链承载量动态调整并发，不靠固定代理上限，也不以过度争用拖慢全部任务。每个执行者使用独立 SwiftPM scratch、DerivedData、日志和输出目录；本 Feature 不运行 Vision Pro Simulator 或真机；独立渲染与同环境性能测量隔离资源，确有必要的 macOS App 交互串行执行。优先复用未变的依赖与同版有效证据，不复制整套缓存。长命令及时检查实际状态、退出回执和文件身份；续接不重复启动同一任务。
- **质量闭环**：可复现缺陷先真实 Red，再实现、验证、独立审查、根因修复与再验证；逐项覆盖所有适用条件、异常、复杂曲目、边界和最大可行组合。独立审查者不得审计自己实施的改动；阶段 Gate 由未参与该阶段实现的代理从实际源码、提交与原始证据给出，No-Go 返回所属工作包修复。不可取得独立代理时如实标注，不能把自审或交叉审查写成独立盲审。既有失败不得通过删除测试、放宽断言或擅自改 golden 核销；确实不能执行的验收逐项记录影响及解阻条件。每包同一任务内清除已替代代码、资产、兼容层和重复机制；收尾仅归档必要版本身份、结果、失败与复现入口，删除可重建临时产物。

按阶段依赖持续推进当前已授权范围，普通技术困难自行诊断，不等待用户逐项指示；只在缺必要授权、输入或硬件等真实阻塞时报告，并继续不受影响的工作。前阶段未通过审计不得进入后阶段正式实施；可并行准备不依赖前阶段实现结论的规范、参考样本及测试方案，不提前核销后续任务。具体依赖见各阶段方案。

## 按完整语义族交付与核销

执行单位是一个可独立验收的记谱语义族，而不是单个 MusicXML 元素、属性、枚举值或规则索引路径。
第 71 批之后，优先集中完成同一语义族的全部剩余缺口，再进入下一族；只有存在独立根因、明确依赖或无法共享验收时才拆分。
不设固定批次数量，也不以批次数、测试数或已核销路径数代替交付质量。

| 任务 | 按语义族集中推进 |
| --- | --- |
| P1-T4 | 调号、拍号、谱号及其他有效书写属性（先收尾当前谱号）；力度、文字、速度与点方向；踏板、移八度及其他方向区间；反复、结尾、小节线、跳转与结构；系统、换行与适用书写布局声明 |
| P1-T3 | 音符、休止、节奏、符头与显式书写事实；临时记号及提示记号；奏法、技术与装饰音；连线、连音组、滑音、琶音等有配对或跨度的音符记号 |

以上为现有任务内的工作分组；每个完整语义族可独立派发、验收和提交，不重复实现已验收的语义。P1-T1 贯穿各族建立证据，T2 的已通过成果继续复用；实际依赖优先于表格顺序。

### 当前并行起点

| 工作包 | 实际入口与可并行边界 | 接入与核销 |
| --- | --- | --- |
| P1-T3 · 第 83 批音高滑动记号 | `MusicXMLNotationDetails.swift` 的 `MusicXMLArticulationAppearance` / `MusicXMLWrittenArticulation`、`ScoreArticulationAppearance.swift`、`MusicXMLCoreMapping+Appearance.swift`、`ScoreNotationProjection.fallbacks`、`GrandStaffWrittenArticulations.swift`、`GrandStaffNotationLayoutService` 及原生绘制。按新接口迁接既有 Red；完整核对四种记号、形状／线型／长度、显隐、书写位置和编辑性样式，不制造实际音高滑动事件。 | 一个整族负责人交付源语义到滚动及纸面墨迹、演奏事件不变、独立参考、全受影响包回归；先于其他冲突修改接入共享入口。 |
| P1-T4 · 谱号及书写属性 | 从既有第 68–71 批及后续限定证据核对仍未覆盖的谱号位置、主谱线、超域八度、属性恢复及复杂组合；`ScoreAttributeTimeline`、`GrandStaffClefInk` 与已有关联测试。 | 可独立补齐夹具、参考及不冲突的实现；与第 83 批共享的投影、度量、布局或 renderer 由同一集成者排序接入。 |
| P1-T4 · 方向、结构及书写布局 | 核对已有 `MusicXMLParserDelegate+Directions.swift`、`MusicXMLStructureExpander`、`ScoreNotationProjection.attributeChanges`、实际方向／区间布局和原谱覆盖；从已验证规则索引筛选真正剩余缺口，按完整族分别派发。 | 先并行调查、准备独立参考和 Red；已确认不冲突的代码可并行，否则等待具体共享契约而非等待整个 T3 完成。 |
| P1-T1 · 规则核销与专业参考 | 现有 `research/p1-reference/schema-contextual-uses.json`、`coverage-baseline.md`、各族已有 evidence；按不重叠的上下文路径分派适用性、规范依据、真实输入及参考渲染。 | 只提供可核对的缺口与测试；指定索引所有者合并记录，实际通过后回填，不以覆盖调查代替实现。 |
| P1-T6 · 历史标准图差异 | [同环境重构前后像素对照](#p1-t6)已排除该夹具的架构重构视觉回归，但旧 golden 仍失败。 | 独立追溯原始视觉差异；先核对语义、几何和实际墨迹，再按根因修复或审查基准。可与 T1/T3/T4 并行调查，共享 renderer 与 golden 的修改串行接入。 |
| P1 · 其他已知回归复核 | [架构 P5 审计](../architecture-refactoring/audit-p5.md)记录历史 Release 的 tie／glissando × partwise／timewise 严格 paper 失败与解析成本残差；以现行代码及后续复验为准。 | 独立复现当前 Debug／Release 和原生适用失败，区分环境、历史及新增问题，根因归所属任务；不把历史失败当作通过。缺失历史原件时以新实际回执验收。解析／渲染性能由 P1/P2 同输入复测，不重开架构重构。 |

上述不是固定代理名单；完成后从未核销规则中持续挑选不冲突的整族。T3/T4 的代码候选、T1 的规范与夹具及验证、独立审查可重叠推进；共同投影与最终画面在集成后的同一提交核验。

每族先筛选现有规则索引及已知缺口，结合规范、实际入口和已通过证据制定覆盖矩阵。
将共享模型、解析分支、几何或绘制机制的规则集中处理；partwise/timewise、谱表/声部、源属性值、缺省、显隐、重复/恢复、跨界及异常条件按实际适用组合参数化验证。
用统一夹具和共同断言验证等价路径，存在不同处理分支或最终效果时补独立断言。
不为每种颜色、字号、谱号或 schema 路径重复启动完整构建、宿主测试和提交，也不为合并批次堆积无关功能。

先集中运行可复现缺陷的 Red，再实现并清理该族共享根因，执行定向 Green 与原生最终效果对照。
同一批完成后集中运行所有受影响独立包完整测试、必要宿主专项和依赖门禁；只有能证明未受影响且版本、环境、触发条件与最终断言仍适用的证据可复用。
按独立可交付结果原子提交，不将多个不相关语义族压成一个提交。

沿用 P1-T1 的上下文索引及原始证据目录，不另建平行看板或通用测试框架。
每条适用路径可引用同一组参数化测试及实际证据，但必须明确其覆盖的处理分支、输入条件、断言层级及最终效果。
仅保留源事实的证据不能冒充布局或可见绘制验收；仅被分组、仅有合法 XSD、仅通过代表性示例或已有部分证据的路径仍有待核销条件。
对条件适用、非目标及格式/元数据项按实际产品职责判定，不将所有 schema 路径等同于可见记谱缺陷，不以缩减范围换取进度。
每族收尾集中回写原有规则索引、证据与 Todo，明确未覆盖组合和下一族接手点。
阶段验收仍遵循本计划的完整规则、真实曲谱、原生视觉、依赖及审计门禁。

## 任务

执行依赖：T1 的全量覆盖清单和基线仍需独立完成；已具备规范依据、真实原谱及可执行 Red 的规则族可进入对应实施任务，不必等待其他独立规则族完成研究。不得因此跳过 T1 或 P1 阶段验收。P1-T5 复用架构重构已交付的依赖检查、正反例及[阶段验收](../architecture-refactoring/audit-p4.md)，不再独立排队实现或重复核销；后续依赖变更走同一门禁，原 Todo 历史状态与 P0 审计保留。

<a id="p1-t1"></a>
### P1-T1 建立适用记谱规则与外部对照基线

- **位置**：`Packages/MusicXML/Sources/MusicXML/`、`Packages/MusicCore/Sources/MusicCore/ScoreNotationProjection.swift`、`Packages/HappyPianistCore/Sources/ScorePreparation/ScoreNotationProjection.swift`、`Packages/PianoNotation/Sources/PianoNotation/`；`PianoNotationTests`、`NotationIntegrationTests`、`HappyPianistAVPTests/Notation/GrandStaffNotationVisualTests.swift`、`HappyPianistTestFixtures/Resources/Fixtures/NotationFidelityPiano.musicxml`。
- 按 MusicXML 4.0 schema 的钢琴适用元素、属性与组合，建立 SDK 类型化格式语义→中立模型映射→几何→实际画面的覆盖核销；每层只断言其职责，必要时另对实际演奏解释及 occurrence 映射做集成验证。沿用现有 7,070 个上下文路径索引，按上文语义族分组并为每条适用路径关联规范依据、参数化夹具和具体断言；区分已支持、部分支持、遗漏、非目标、非法输入。避免只核对 glyph 列表或把分组视作验证完成。
- 固定同版真实曲谱：`Resources/Music/` 中 Bohemian Rhapsody、The Awesome Piano、Under Pressure、Despacito，及 `Resources/Music/satie-gymnopedie-1/satie-gymnopedie-1.performance.musicxml`；区分萨蒂原版与演奏版。增加有明确许可的专业复调、浪漫派、高难度和现代钢琴曲，以及独立原创极端夹具。用户提供的四首曲目仅用于本地研究，按要求由 LFS 管理；其重新分发权尚未核实，Release 不打包。
- 选择至少一个独立成熟制谱引擎对照整套样本；尝试第二引擎复核争议片段。记录版本、来源、许可、输入哈希、字体、缩放和显示范围；可用外部 CLI 离线渲染，但不引入正式运行时。先测现有代码的完整度、碰撞、加载/滚动成本；用同一片段对比成熟引擎，只有实测缺口、许可证兼容、visionOS 可用及原生集成成本成立，才决定复用具体实现或继续原生修复。
- **完成判据**：保存可复现基线、全部适用规则的证据与缺口归属；每个已知缺口都有所属后续任务和失败夹具（共享根因的缺口可共用覆盖矩阵及参数化失败用例）。比较不超过为决策所需的范围；外部工具不可用时记录原因、采用可得独立参考，不伪造基线。证据归本 Feature research，测试夹具归现有测试目录。没有必要为此建立通用制谱测试框架。

<a id="p1-t2"></a>
### P1-T2 完整呈现渐强渐弱发夹及其跨界延续

- **位置**：`MusicXMLModels.swift` 的 `MusicXMLWedgeEvent`、`MusicXMLParserDelegate+Directions.swift` 的 `recordWedgeEvent` / `applyDirectionOffset`、`MusicXMLStructureExpander`、`MusicXMLScore+PartFiltering`、`MusicXMLVelocityResolver`、`ScoreNotationProjection.marks`、Notation 的 model/layout/renderer。
- 将 wedge 的书写身份、范围、开始/结束/continue、placement、spread、niente、line-type、显式位置等适用源属性贯通。SDK 按格式 scope/number 与文档结构建立源端点关联，再映射为中立 span 与 occurrence；保留相互重叠、跨小节/谱表/视口与反复后的真实关联，Core 和记谱不重解析 XML 编号。复用现有方向事件和区间机制，不另建一套力度解释；显示独立于力度曲线及 MIDI。
- **验证**：先让萨蒂 24 个原始 wedge 元素逐一可追踪的测试失败，再核对正确区间数量、方向、跨度、端点、放置、截取和实际墨迹（元素数不等于发夹数）。补全同编号不同 scope、嵌套、offset、continue、缺失端点、非法值、反复及宽窄视口；原有 `MusicXMLParserWedgeTests`、力度解释、结构展开及演奏计划保持正确，不因显示添加或改动播放事件。

<a id="p1-t3"></a>
### P1-T3 完整保留钢琴音符与奏法记号

- **位置**：`ScorePerformanceNotation.swift`（MusicCore）、`MusicXMLPerformanceNotation.swift`、`MusicXMLParserDelegate+Notes.swift`、`MusicXMLParserDelegate+Elements.swift`、`ScoreNotationProjection.SourceNote` / `fallbacks`、`GrandStaffGlyphToken`、`GrandStaffNotationModels.swift`、布局与 renderer；既有 articulation/grace/tuplet/attribute tests。
- 按 P1-T1 核销补齐合法钢琴音符与休止类型、不同符头、cue/grace、附点、特殊临时记号与提示升降号、显式 stem/beam（含跨谱表）、符杠钩/feathered、颤音、回音、倚音、波音、震音、非琶音、琶音、重音、音高滑动记号（scoop/plop/doit/falloff）、指法及替换指法、延长记号样式等。类型化格式声明、附着与源关联由 SDK 提供，中立显示语义和样式按[现行边界](../../../docs/architecture.md#target-package-boundaries)映射，真实演奏解释分离；不把原 attributes 字典改名后继续在 Core/记谱中解析。具体是否已有支持以基线为准，避免重复重写。
- **验证**：十四种时值、复附点、嵌套连音组、符头/休止/升降号/装饰音组合和跨小节/谱表绑定；source→projection→glyph→像素对应。已有省略策略中的合法钢琴项变为正向断言；非法或明确非目标项给出可追踪原因，不用普通音符掩盖含义。微分音等无法用标准 88 键准确演奏的记谱仍保持源显示，不误称可精确播放。

<a id="p1-t4"></a>
### P1-T4 补齐方向事件、踏板、结构与书写布局语义

- **位置**：`MusicXMLParserDelegate+Directions.swift` / `+Elements.swift`、`ScoreAttributeTimeline`、`MusicXMLPedalTimeline`、`MusicXMLStructureExpander`、`ScoreNotationProjection.marks` / `attributeChanges`、`GrandStaffNotationLayoutService` / renderer。
- 补齐钢琴适用的力度组合、文字和速度（含节拍单位/附点）、8va/8vb/15ma、踏板线及 Ped/释放/变化/继续（sustain、sostenuto、una corda 的源记号与控制器区分）、D.C./D.S./Fine/Coda、反复与 ending、不同小节线、弱起、复合及变拍子、调谱号变化、书写音高、换行/系统提示等。SDK 解释并保留源 placement、print-object、relative/default-x/y、style、属性恢复与反复结构；中立映射提供明确的可见性、坐标单位、样式和已关联跨度，记谱处理布局及源固定排版与滚动视图的冲突，不读取 XML 字典补语义。
- **验证**：同 tick 多方向、不同 scope、改变/恢复调拍号、谱表角色、跨段落指示、反复出现与跳转后原谱身份；确认显示与播放独立，尤其隐藏的演奏编辑标记、sound-only 指令不进入可见谱面。完整谱面源记号与用户可见画面逐项对照，不用运行时力度曲线推断不存在的原谱符号。

<a id="p1-t5"></a>
### P1-T5 将 SPM 单向依赖与独立性变为自动化回归门禁

- **依据与位置**：沿用 [P0 依赖契约](plan-p0.md#responsibility-boundaries) 和 [实际架构](../../../docs/architecture.md)。核对 `Packages/*/Package.swift`、`Tools/PerformanceExport/Package.swift`、主 App 与 Roamer 测试工程的 package/product 引用。现有 `Tools/Build/check-spm-dependencies.py` 与 `Tools/Build/test-check-spm-dependencies.py` 已提供可重复执行的检查和隔离夹具；复用同一入口，不重拆包或另建检查器。
- 沿既有检查器核对真实 manifest、target/product 引用与源码消费，检查包级和 target 级有向无环、直接及传递依赖是否符合现行职责。区分正式 target、测试 target、离线工具和外部依赖；核对源码的直接/条件 import、重新导出及产品测试依赖泄漏，禁止 MusicCore 引入上层、MusicXML/PianoNotation 互相依赖、MIDIFile/MIDIIO 相互耦合，亦不得引入产品准备、宿主或接触求解。HappyPianistCore 对 PianoNotation 的依赖只允许用于集成测试，RoamerAutomation 只进入测试工程。新增模块或合理依赖变更须显式审查其职责及规则，不以关闭检查解决失败。
- **目标边界衔接**：当前门禁核对[已落地模块边界](../../../docs/architecture.md#target-package-boundaries)；[独立架构计划 P2-T1](../architecture-refactoring/plan-p2.md#p2-t1)已移除 MusicXML → MusicCore 依赖并收紧同一检查规则和正反例，不再保留该过渡例外。[P0 补充审查](audit-p0-package-independence.md)仅记录原阶段事实，不追溯改写，也不建立平行门禁。本任务不实施格式模型迁移；图门禁之外须按[独立能力验收](../../../docs/testing.md#independent-capability-acceptance)证明 SDK 能力保全，已有依赖图检查结果不替代此要求。
- **接入**：使用已有 `make check:dependencies`；现有 `make test:simulator` / `make test:device` 在构建测试前复用同一检查，独立 package 的阶段验收也运行该入口。违规输出包/target、具体边或完整循环路径并返回非零；manifest 解析失败或无法解析本地依赖不得静默通过。不要求启动模拟器、不新增运行时依赖、测试框架或平行规则文件；在 `docs/testing.md` 记录实际入口，不未经授权修改 GitHub Actions。
- **验证**：真实当前图通过；在隔离临时夹具中分别引入自环、双向及多级循环、无环但越层的边、传递反向耦合、未声明 import/重新导出、测试依赖进入生产及错误 product/path，均须准确失败；合法共享依赖、同一依赖身份被多入口使用、仅测试依赖、条件 import 与新增合规 target 不误报。覆盖 manifest 解析错误、缺失文件、重复身份及路径差异，确认单独命令与实际测试入口的退出状态一致。不得修改正在开发的真实 manifests 构造失败夹具。以后阶段修改依赖或新增包时运行同一检查，并在阶段审计核销。

<a id="p1-t6"></a>
### P1-T6 定位并解决历史标准图渲染差异

`grandStaffNotationStandardImageRendererMatchesVisualGolden()` 长期失败。2026-12-14 在同一 visionOS 27.2 模拟器环境中，重构前 `a23fd613` 与重构后 `679c9307` 的独立消费者均产生完全相同的 800 × 320 RGBA（1,024,000 字节），采样墨迹均为 1020；旧基准要求 1000。
实际 SHA-256 为 `6dfb422082b06763d3eefe7b374683feac63efddef345b7c094af754736fe15b`，旧基准为 `e47738571dbc50f5b781273b91e4220c73fcf4046a7ae27144c2da76ecaf411e`。
两次严格测试均失败；已排除该夹具的架构重构视觉回归，但尚不能判断历史变化来自正确的记谱改进、实际视觉缺陷或测试环境。见[架构复审结论](../architecture-refactoring/audit-p3.md)及[原始像素、源码与结果包](../architecture-refactoring/research/post-delivery-continuation-20261214/golden/)。

- **位置**：`HappyPianistAVPTests/Notation/GrandStaffNotationVisualTests.swift` 的 `visualNotationModel`、`visualSnapshot`、`normalizedSnapshot` 与上述严格测试；现有 `visual.golden.txt`（`HappyPianistTestFixtures/Resources/Fixtures/NotationFidelity/`）。沿 `MusicXMLParser` → `ScoreNotationProjection` → `GrandStaffNotationPresentationViewModel` → `GrandStaffNotationRenderer` → SwiftUI `ImageRenderer` 核对源事实、几何、字体和像素归一化，不另建渲染器或测试框架。
- **定位与处理**：追溯旧基准提交 `f1ee4451` 至重构前的相关变更；固定输入、字体、800 × 320 视口、scrollTick 960、谱线间距 14、displayScale 2 和 rasterizationScale 1，区分字体／SDK／系统栅格化差异与真实布局、字形或墨迹变化。尽可能定位首次变化的提交及具体符号／区域；无法还原旧环境时明确证据上限。使用实际图像差分、几何和规范／独立专业参考核对五线谱；若存在产品缺陷，从所属共享语义或绘制根因修复；若是测试环境不确定性，修复基准可重复性；若证实为正确且经过独立视觉审查的变化，才有依据更新旧基准。保留原 Red，不通过容差放宽、删除断言或直接替换哈希核销。
- **验收**：将共享渲染的原严格断言迁入 macOS 集成测试，按同环境证据定位并修正根因或经独立审查确认基准契约，保持严格、可重复的断言；原 visionOS 专属基准的实际复验归 R1。检查同根因涉及的滚动谱、纸面及实际演出谱面，覆盖 macOS 的 Debug／Release 包测试及离屏实际画面、明暗主题、显示比例与视口、长曲和密集符号组合；历史 visionOS 严格 golden 原件及断言保留，移植共享渲染断言至独立集成层并明确各平台基准；源书写事实、实际演奏事件和高亮关联不退化。先专项 Red→Green，再运行受影响完整套件及本阶段门禁；visionOS 原平台专属结果交 R1 核验，不能假称其旧 golden 已通过；macOS 当前严格基准仍须独立证明。其他适用条件按既有验证约定单列。不得将这一个夹具的像素等价扩大为全部记谱质量已通过。

## 阶段验收

- P1-T5 复用既有依赖边界检查及正反例验收；P2–P4 的依赖变更继续通过同一门禁，不另排重复实现。

- 以 P1-T1 的适用规则与真实样本为全集，按解析、投影、布局、渲染四层逐项核销；每个合法适用语义须有实际显示及与原谱对应的断言。新增合法项不再被静默丢弃。
- 覆盖 partwise/timewise、XML/MXL、UTF-8/UTF-16、不同 divisions、空/缺失/非法/超限输入、正常与极端音区/时值/密度、多声部/跨谱表、反复与切换、隐藏标记和显式覆盖；验证所有适用单项、边界及最大可行组合。稳定问题 Red→Green，并复跑同一 helper 的全部实际入口。
- 按[记谱引擎验收](../../../docs/testing.md#notation-engine-acceptance)运行所有受影响独立 package 及产品 package 的 macOS 完整测试，核对 MusicXMLTests、ScorePreparationTests、ScorePerformanceTests、PianoNotationTests、NotationIntegrationTests。现有 Host 中不依赖宿主的记谱断言按实际职责迁入上述测试层，保留夹具、参数、严格断言和实际像素；不复制实现或以纯几何替代绘制。真正依赖 AVP 宿主的断言留在原测试目标交 R1 集成验收，不把运行 App、`make test:simulator`、Roamer 或真机设为本阶段门禁。核对实际执行数、完整退出状态和未覆盖边界。
- P1-T6 的历史标准图差异须完成根因定位、处理及严格回归验收，不因已证明重构前后等价而自动关闭。
- 本阶段记录精确的现有视觉不足，允许排版问题进入 P2，但不得把记谱语义遗漏留给 P2；同步 `docs/data-flow.md` 与实际测试说明。未测项说明环境、原因、影响、替代证据、补验及是否阻塞。
