# P1｜以规范和真实曲谱补齐记谱语义

在 [P0](plan-p0.md) 独立记谱边界落地后，交付可逐项核对的钢琴记谱能力与专业对照基线，修复原谱信息从解析到呈现的遗漏。P2 在此基础上提升排版，不以修改音符事实换取视觉效果。

## 方案

2026-12-14，第 83 批 scoop/plop/doit/falloff 已由 `f5f3fd92f18b4e0aea0dc2aa323bec9dd0e41317` 交付。
四种记号的类型化声明、源身份、形状／线型／长度、显隐、编辑性样式、全局坐标与真实滚动／纸面墨迹已贯通，书写记号不制造演奏事件。
原始 2 定义／8 实例、700 issues 的 [macOS Red](research/p1-reference/PitchGestures-resume-red-macos-02.json) 保留；最终定向 9 定义／38 实例通过。
包含本批与 [T6 macOS 基准](#p1-t6) 的冻结源码在 Debug／Release 各通过四包 852 定义（MusicCore 63、MusicXML 218、PianoNotation 154、HappyPianistCore 417），23 个本批提交文件与冻结 hash 一致。
完整命令、8 份原始日志、11 张新版原生 PNG 和数值边界见 [最终回执](research/p1-reference/PitchGestures-final-macos-01.json) 与 [提交对应](research/p1-reference/PitchGestures-commit-receipt.json)。本轮未启动 App 或 Simulator。

独立审查确认旧 Verovio 80/80 loaded 没有绘制这一族，不能计为可见样式支持；LilyPond 转换仅可对照基本 doit/falloff 方向，未完整保留 scoop/plop、线型或隐藏。
四方向与属性契约依据 MusicXML 官方定义，实际呈现另由共享原生渲染、严格断言与独立审图验证；具体参考限制见上述回执。
当前继续[已确认的剩余工作](#remaining-semantics)，不重复第 82–83 批；P1-T1/T3/T4/T6 与阶段 Gate 尚未完成。

2026-12-15 集中回归：`d3cb152a`、`9f8c457c` 修复反复小节线重复绘制及谱表/首小节测试契约；冻结 Core Debug/Release 各 702 定义/2387 实例、Notation 各 187/956，零失败零跳过，13 源/39 sweep/44 visual、冷纸面、默认迁移与依赖门禁通过；其余三包复用未变闭包。`c31f51a3` 测试扫描复用 SIMD，定向通过及 72 个像素 hash 不变，尚待完整双配置复验。详见[回执](research/p1-contract-recheck-20261215.nJ8Ius/verification.md)。当时有 3,555 条适用/条件适用索引路径仅 family-routed；独立阶段审计尚缺，不得将全量回归通过等同 P1 完成。

同日接续：`5aa7edcd` 建立不可变谱表归属索引及按真实小节 occurrence 的末端声明索引，消除边界准备阶段重复全曲扫描。双 Part 128/512/2048 小节隔离 Debug 对照分别 14.9/58.5/143.4 倍，256/1024/4096 边界记录 SHA 完全一致；正式接入后 MusicCore 3 定义及 Notation 2 定义定向通过。首次集中冷纸面 1/1 实际通过，但同时写入跟踪索引导致正式工作树指纹变化，Gate4 无效，不计正式验收。冻结前串行完成索引更新；新增 43+294 条精确有界证据，3,218 条适用/条件适用路径仍仅 family-routed。见[覆盖基线](research/p1-reference/coverage-baseline.md#current-scope-review)；最新组合 Gate5 已完成双配置集中复验，见下段；独立阶段审计仍待执行。

Gate5 冻结 `b2dd8d30`，724 个包内及批准输入；MusicCore、PianoNotation、PianoPerformance、HappyPianistCore 各重新运行 Debug/Release 全量，MusicXML 140 个独立包输入与 Gate2 完全一致而复用两配置实证。Core 各 702 定义/2,387 实例，全部全量零失败/零跳过；冷纸面、默认迁移及 11 包/37 目标与 11 项依赖守卫通过。Gate3 与 Gate5 两配置的 44 参考图及 39 滚动扫掠记录除耗时字段外一致，故 `c31f51a3` 与 `5aa7edcd` 已取得完整组合验证。见 [Gate5 核对回执](research/p1-contract-recheck-20261215.nJ8Ius/gate5-verification.json)。追加 49 条音符力度及 57 条条件技术记号有界证据，合计 443 条；当时 3,112 条适用/条件适用路径仍仅 family-routed。Release 原始日志缺 26 条启动事件，已用同一二进制、禁并行选择性补验 6 定义/68 实例并独立保留回执。Gate5 是集成者实证核对，不是未参与实现者的独立阶段审计，不提前完成 P1。

2026-12-16 接续：装饰音 `trill-sound` 的 7 个声音属性在 13 个音符／小节线宿主、partwise/timewise 两种文档形式上的 182 条路径取得限定实证。新增真实产品准备、原谱属性保真及滚动／纸面逐像素对照测试，Debug/Release 各 26/26；130 份双配置逐字相同的实际 XML 全部通过冻结 XSD，Canvas 跨配置记录一致。声音属性不改变可见装饰音，但其播放解释尚未在本批实现或验证，不改变 scope。当时 2,930 条适用/条件适用路径仅 family-routed，其他已关联路径仍受具体断言边界限制。见 [装饰音回执](research/p1-contract-recheck-20261215.nJ8Ius/trill-sound/coverage-reconciliation.json)；Gate5 [视觉核对](research/p1-contract-recheck-20261215.nJ8Ius/gate5-visual-receipt.json)另确认两配置实际 PNG 与记录一致、固定基准及必需专项通过。新测试增量采用双配置定向验收，生产源码不变，最终阶段审计和最新全集合流仍待。

2026-12-16 接续：点记号 font-size 真实产品准备测试发现单音震音渲染丢弃独立字号及颜色。改由每个书写符号的样式决定墨迹、合并身份、符干与横向空间；默认墨迹保持不变。Debug/Release 各 7 定义通过（新专项各 60 实例），480 份实际 XML 双配置逐字相同且均过 XSD，双配置 480 份原生滚动／纸面记录完全一致；与 Gate5 各 84 条既有单音震音探针完全一致。独立 Notation Debug 四项通过。50 条字号路径新增限定证据，8 条旧证据不改写，剩 2,880 条适用/条件适用路径仅 family-routed。见[逐路径回执](research/p1-contract-recheck-20261215.nJ8Ius/point-font-size/coverage-reconciliation.json)。双音成对震音字号、其他字号及组合、零音符主体下的独立显式正字号、最新全集合流与独立阶段审计仍待。

当前正式链为独立 `MusicXMLParser` → 类型化 `MusicXMLScore` → `ScorePreparation` 的 `ScoreNotationProjection(sourceScore:)` 与 `associatingPerformance` → `PianoNotation` 的 `GrandStaffNotationLayoutService`、`GrandStaffNotationRenderer` 与 `GrandStaffScorePaperRenderer`。MusicXML 负责格式语义、源关联与结构；MusicCore 持有中立书写事实；ScorePreparation 显式组合与映射；PianoNotation 仅消费中立模型。以[现行模块边界](../../../docs/architecture.md#target-package-boundaries)和当前源码为准，P0 历史路径不再是实施入口；已完成的发夹及依赖门禁继续复用。

参考：[MusicXML 4.0](https://www.w3.org/2021/06/musicxml40/)、[wedge](https://www.w3.org/2021/06/musicxml40/musicxml-reference/elements/wedge/)、[SMuFL 1.4](https://www.w3.org/2021/03/smufl14/)、[MuseScore](https://github.com/musescore/MuseScore)、[LilyPond](https://lilypond.org/)、[Verovio](https://github.com/rism-digital/verovio)。当前字体固定为 Bravura 1.392，canonical 名称与同版 metadata／许可证身份见[冻结来源](research/p1-metronome-20261214/canonical-symbols/upstream/sources.json)。外部引擎是独立对照而非绝对真值；规范、原谱与专家判断共同裁定。不开源的 Logic Pro 不作为源码依赖。

<a id="parallel-execution"></a>
## P1–P4 共用并行执行约定

以独立可交付结果为工作包，按实际依赖动态调度，不按文件数量、属性数量或固定代理人数切割。
主代理负责 Todo、范围、依赖、集成顺序和最终验收；独立子代理承担研究、实现、代码／文档修改、测试、交叉审查与获授权的原子 Git 提交。每包派发前明确父任务 ID、交付范围、基线提交、允许修改的文件／共享接口、前置条件、验收命令及证据；用中文交接。完成、失败或阻塞后立即回收结果，派发下一可执行包或补验／修复代理，不限首批人数，不因某一包等待而闲置其他独立任务。中途不随意改派目标；确需调整先完成可交接状态。只有内置子代理可用时才使用；不可用则如实说明并独立执行，不通过外部 Codex 会话替代。

- **并行写入**：优先隔离代理工作区；同一共享文件、API、fixture、golden、索引、manifest、文档或状态表在同一集成轮次只有一个写入者。能独立修改的实现可并行；共享入口的候选在隔离环境准备并由指定集成者串行接入，不能隔离时仅一名写入者，其余做研究、夹具、测试或审查。每次接入前核对最新提交、冲突与依赖，接入后重建并复跑受影响组合；禁止覆盖其他代理改动或用旧构建证明新源码。分支、远端操作和 PR 仍遵守仓库授权，不直接推 main。
- **持续执行**：用现有 `todo.toml` 记录父任务状态，当前会话 Todo List 追踪每个语义族工作包、负责者、依赖和实际回执；不另建永久看板，不把 `current_task_id` 当作唯一可并行任务。共享 Todo、7,070 上下文索引及阶段文档由指定责任者串行回写。完成独立改动即原子提交并同步所属文档；整族核销后才完成对应父任务，不以批次数或代理数量计完成度。
- **资源与验证**：可并行的规范审查、独立参考渲染、纯逻辑测试与隔离构建充分并行；按实际 CPU、内存、磁盘和工具链承载量动态调整并发，不靠固定代理上限，也不以过度争用拖慢全部任务。每个执行者使用独立 SwiftPM scratch、DerivedData、日志和输出目录；本 Feature 不运行 Vision Pro Simulator 或真机；独立渲染与同环境性能测量隔离资源，确有必要的 macOS App 交互串行执行。优先复用未变的依赖与同版有效证据，不复制整套缓存。长命令及时检查实际状态、退出回执和文件身份；续接不重复启动同一任务。
- **选择性测试**：P1–P4 日常研发和工作包交付默认按实际影响范围执行 Selective Tests，具体选择、升级及集中回归规则见[记谱引擎验收](../../../docs/testing.md#notation-engine-acceptance)。同一轮共享模块的多个候选不各自重复五包 Debug／Release 全量测试；由集成者在合流检查点及阶段 Gate 统一验收，保留所有适用条件与最终效果判据。已在执行的验证正常收尾，不重复启动。
- **质量闭环**：可复现缺陷先真实 Red，再实现、验证、独立审查、根因修复与再验证；逐项覆盖所有适用条件、异常、复杂曲目、边界和最大可行组合。独立审查者不得审计自己实施的改动；阶段 Gate 由未参与该阶段实现的代理从实际源码、提交与原始证据给出，No-Go 返回所属工作包修复。不可取得独立代理时如实标注，不能把自审或交叉审查写成独立盲审。既有失败不得通过删除测试、放宽断言或擅自改 golden 核销；确实不能执行的验收逐项记录影响及解阻条件。每包同一任务内清除已替代代码、资产、兼容层和重复机制；收尾仅归档必要版本身份、结果、失败与复现入口，删除可重建临时产物。

按阶段依赖持续推进当前已授权范围，普通技术困难自行诊断，不等待用户逐项指示；只在缺必要授权、输入或硬件等真实阻塞时报告，并继续不受影响的工作。前阶段未通过审计不得进入后阶段正式实施；可并行准备不依赖前阶段实现结论的规范、参考样本及测试方案，不提前核销后续任务。具体依赖见各阶段方案。

## 按完整语义族交付与核销

执行单位是一个可独立验收的记谱语义族，而不是单个 MusicXML 元素、属性、枚举值或规则索引路径。
第 71 批之后，优先集中完成同一语义族的全部剩余缺口，再进入下一族；只有存在独立根因、明确依赖或无法共享验收时才拆分。
不设固定批次数量，也不以批次数、测试数或已核销路径数代替交付质量。

| 任务 | 按语义族集中推进 |
| --- | --- |
| P1-T4 | 调号、拍号、谱号及其他有效书写属性；力度、文字、速度与点方向；踏板、移八度及其他方向区间；反复、结尾、小节线、跳转与结构；系统、换行与适用书写布局声明 |
| P1-T3 | 音符、休止、节奏、符头与显式书写事实；临时记号及提示记号；奏法、技术与装饰音；连线、连音组、滑音、琶音等有配对或跨度的音符记号 |

以上为现有任务内的工作分组；每个完整语义族可独立派发、验收和提交，不重复实现已验收的语义。P1-T1 贯穿各族建立证据，T2 的已通过成果继续复用；实际依赖优先于表格顺序。

<a id="remaining-semantics"></a>
### 当前语义工作包

以下是当前接续入口，不代表其余 7,070 条上下文路径均已核销；路径数不等于独立功能数，工作包数量也不是完成判据。
按共同模型和根因交付，P1-T1 的索引由指定责任者合并。原七族审查保留在[语义审查原件](research/p1-reference/resume-p1-semantic-review-20261214.md)，后续范围裁定、原始失败和索引一致性以[现行覆盖基线](research/p1-reference/coverage-baseline.md#current-scope-review)为准。

| 工作包与父任务 | 当前断点与入口 | 实施及验收边界 |
| --- | --- | --- |
| XML lexical 归一化 · T1/T3/T4 | 本轮交付 57 路径（含两个 clef hunk），[冻结清单](research/p1-lexical-20261214/final-owned-paths-after-point.json)逐文件对应正式源码。XML token 仅 collapse 四种 XML 空白；xs:string、大小写及非法 NBSP 保持严格，原 attrs 与源身份保留；ID/IDREF 贯穿 timewise 分组与实际演奏关联，独立演奏容错不用于绘谱。 | note、accidental-mark、notehead-text 的非法 accidental token + 合法 canonical 现在保留明确字形并给出诊断；显式无效 pitch/clef 不伪造普通音符／缺省谱号。Point／Met 联合 621 输入的五包 Debug／Release 共 10 个全量阶段均 exit 0、0 skip／issue，Core 各 509 定义／1479 实例；13 源／39 sweep／44 raw 与 32 公开图通过。见[词法回执](research/p1-lexical-20261214/implementation-receipt.md)及[联合原始验收](research/p1-metronome-20261214/joint-capture-final-validation.json)；Met 捕获纠偏由下述工作包独立交付，key-accidental 后续包与音符附属力度不在这 57 路径内，父任务仍未完成。 |
| key-accidental 非法声明状态 · T1/T4 | 独立 3 路径接入：SDK 的严格词法结果映射为 ScoreKeyAlteration 的中立声明位；合法或非法原 token 均保留，有效 canonical 字形仍可显示。Core 不解析 opaque 文本，不借 note ID 伪造属性诊断；属性继承与合法声明恢复沿已有事实传播。 | 原件 Red 1 定义／4 实例／4 issues → 同件 Green；冻结 613 文件的最终专项 Debug／Release 各 6 定义／21 实例，exit 0、0 skip／issue，两个配置的 40 XML／40 PNG 逐字相同。partwise／timewise、header／change、双谱表、恢复及完整演奏事件均已核对，见[独立回执](research/p1-lexical-20261214/key-accidental-followup/receipt.md)；3 文件逐字等于已验候选，最新组合的集中回归另由合流检查点执行，不完成父任务。 |
| 非 pitch 点记号共享坐标 · T3/T4 | 真实 Red→共用根因修复本轮正式接入：22 个生产文件及 5 个测试文件覆盖全局 tenths、物理 staff 与 notation 缩放、点线连接及原生可表示性，移除被共同机制替代的 pitch 坐标特判。同版 Core Debug／Release 各 491 定义／1418 实例、零 skip／issue 已通过。 | PianoNotation 双配置各 159 定义、360 个 paper 条件、37 种点记号 × 3 种比例的 111 组条件及 14 条旧标准图均有实际通过证据；13 源／39 sweep／44 raw 与 32 公开 PNG 在两配置及原迁移基准三方严格一致。当前 XML／Metronome 组合已由[本次联合验收](research/p1-metronome-20261214/joint-capture-final-validation.json)复核；下述独立 caps 及其他未完族仍按各自范围另验，不能用公共位置修复核销。输入身份及完整回执见[点坐标证据](research/p1-point-coordinates-20261214/verification.md)。 |
| 复杂节拍器／节奏等式 · T4 | 本轮接入[冻结的 12 路径](research/p1-metronome-20261214/metronome-final-paths.json)：beat-unit-tied、两种节拍器语法、14 时值／附点、8 层 beam/hooks、连线／嵌套 tuplet、relation/arrows 及 per-minute 局部字体贯通 SDK→中立事实→实际滚动／纸面墨迹。maxima／long 连线与 tuplet 避让已据实际 Red 修复，旧的简化书写解析分支已移除。 | XML／Point 联合五包 Debug／Release 十个完整阶段及 13 源／39 sweep 严格基准已通过；仅测试捕获 helper 改为显式 8-bit sRGB 后，八次专项的 280／24 导出跨配置、重复及上下文逐字一致，原捕获失败保留。见[联合验收及边界](research/p1-metronome-20261214/joint-verification.md)。显示不补造 sound tempo；原 quarter+tied eighth 播放错误由下述独立速度解释工作包闭合，[原始播放 Red](research/p1-metronome-20261214/grammar-and-legacy-sdk.log)保留，父任务保持进行中。 |
| 完整节拍速度解释 · T4 | 本轮接入[九路径冻结](research/p1-metronome-20261214/tempo-interpretation/tempo-final-nine-paths.json)：播放复用 typed metronome grammar，将 14 时值、各自附点与全部连结单位求和；公有 notationBeatUnits 保留完整书写单位，移除旧单值字段、全局附点状态与重复解析。sound 优先、sourceDeclarations、scope／offset／反复沿原事实传播。 | 原 quarter+tied eighth=80 两根输入实际 40→120。基于 f444c4b6 的最终 625 输入，最小 Debug SDK 23／62、Core 4／23；完整受影响 Release SDK 96／343、Core 11／32，零 skip／issue。208 SDK 输入、144 product 导出、280 原生文件分别与有效旧 Debug／接受基准严格相同；完整身份、原始失败及选择性证据复用见[验证](research/p1-metronome-20261214/tempo-interpretation/verification.md)。本族不完成 T4；共享时钟由下述独立工作包闭环。 |
| 共享速度时钟 · T4 | 本轮接入[五路径冻结](research/p1-metronome-20261214/tempo-clock/clock-final-five-paths.json)：仅改 ScoreTempoMap 生产实现，移除任意 BPM 下限与固定斜率阈值，使用查询端实际 BPM、稳定对数平均积分及局部 segment 时长，修复极慢值、ramp 内部查询、长段和巨大起点单 tick 的真实 Red。首个未来 tempo 回填 tick0 经原测试确认，保留既有契约；六个 Host 纯逻辑测试原体迁入共享入口并删除旧副本。 | 基于 7903a9f3 的最终 627 输入，Debug／Release 各共享演奏 72／232、Core 11／36，零 skip／issue；48 数值观察、168 实际产品导出跨配置逐字一致，56 XML 均过 XSD，旧 tempo 144 导出完全保留。[验证与原始 Red](research/p1-metronome-20261214/tempo-clock/verification.md)含实际二进制、前后源、迁移原体及巨大绝对 Double 时间的量化边界；不冒称任意大起点调度精度，不完成 T4。 |
| 音符附属力度 · T3/T4 | 本轮接入[冻结 13 路径](research/p1-lexical-20261214/note-dynamics/candidate-final-03-13-paths.json)：SDK 捕获 note/notations/dynamics 的 typed runs、原文、ordinal 与编辑层，复用中立 note owner 和既有 Canvas／paper；26 标准力度、混合文本、隐藏／恢复、chord／grace／cue／rest、反复身份均贯通。SDK 明确 dynamics／symbol／segno／coda 的 musical-position 原点，Core 只枚举映射；绝对坐标的列宽遗漏已据 coda 原件修复，不新增演奏事件。 | source03 受影响专项 Debug／Release：SDK 各 18 定义／66 实例，Core 各 17／62（本族 10／53），全部 exit 0、0 skip／issue；87 XML／87 PNG 跨配置逐字及像素相同，80 个独立实际输入通过冻结 XSD。PianoNotation 各 13／19 与未变独立包按精确闭包复用；5 组原 Red→同件 Green、Met 280 输出相等及源码／锁／二进制见[回执](research/p1-lexical-20261214/note-dynamics/implementation-receipt.md)。旧 source01 全量单独归档，最新组合全量与 Reference 由合流检查点集中执行，父任务未完成。 |
| 和弦标记／数字低音 · T1/T4 | 本轮接入[33 路径冻结清单](research/p1-lexical-20261214/harmony-figured-bass/final-source-01/manifest.json)：独立 SDK→中立 measure 声明→真实准备／反复关联→既有原生 Canvas／paper 贯通。保留 root/numeral/function、全部 33 kind、bass/degree、层叠、text override 与源样式；数字低音按后续首个 regular note 绑定，duration 仅移动局部数字位置。实际 3／4 谱表延长线与共同 content extents 复用 Point 的真实锚点；不生成伴奏，吉他 frame 仅保留源事实。 | 基于 c76945d2 的最终 641 输入，SDK Debug／Release 各 12 定义／42 实例、exit 0；Core 各 33／169、0 skip，本族 19／87 与歌词等 10／78 均通过。两配置仍因既有 geometry golden 的同一 1 issue 退出 1；基底及琶音横向倍率单因子控制已复现，旧预期由下述独立 oracle 修正核销；本段历史退出 1 原样保留，不计作 Harmony 增量失败或冒称原轮全绿。SDK 46 XML、产品 135 XML＋135 PNG 跨配置逐字相同；原始九组 Red、完整退出／锁／二进制、外部参考实际边界见[实现回执](research/p1-lexical-20261214/harmony-figured-bass/implementation-receipt.md)。其余族、集中合流与父任务仍未完成。 |
| canonical SMuFL 与可见技术／声部分谱符号 · T1/T3/T4 | 本轮接入[29 路径冻结](research/p1-metronome-20261214/canonical-symbols/canonical-final-29-paths.json)：固定 SMuFL 1.4／Bravura 1.392 的 3449 个名称映射，并以真实字体可用性取字形；symbol、四种 other 扩展、harmonic、technical arrow、eyeglasses、principal-voice／staff-divide 贯通 typed SDK→中立 point 事实→同一 Canvas／paper。空正文 canonical 不再丢失；未知名称不猜字形，分析文字与 none 不生成墨迹，声音和源身份保持。 | 联合主轮 Debug／Release 各 SDK 32 定义／79 实例、PianoNotation 22／193、Core 33／128，全部 exit 0、0 skip／issue；测试对照修正后的五原件各 1／5，以及 single 开放 V 头真实 Red→原生 2／5＋产品 1／1 的双配置补验均通过，按精确差量复用未变范围。255 SDK 输入、最终有效 416 个产品导出跨配置逐字相同，104 产品 XML 全过 XSD。原始失败、source／锁／二进制、官方图与 LilyPond 实际支持限制见[验证](research/p1-metronome-20261214/canonical-symbols/verification.md)；不完成父任务、专业避让或分页。 |
| 条件技术记号与零形空弦 · T1/T3，共享词法／失败出口属 T4 | 本轮接入[14 个包内路径](research/p1-lexical-20261214/conditional-technical/final-source-03/paths.json)：fingernails、snap-pizzicato、string、stopped/open/half-muted 与独立 open-string 贯通 SDK typed 声明、中立 note owner、真实准备／反复及同一 Canvas／paper。弦号保留作者编号语义，大编号沿既有文字圈线显示；open-string 为零形、不是 open 圆形或指法。共同 SMuFL 名称按真实 NMTOKEN 判断，合法未知字形在 Prepared.symbolFailures 以原 mark ID 保留失败；empty 叶与 element-only 父空白分开。 | source02（GROUP 14b7／669 输入）Core Debug 35 定义／149 实例、必要 Release 8／38；source03 叠入正式分类器 e6e4d5db（670 输入），最小 Debug 组合 4／46，均 exit 0、0 skip／issue。Release 证据仍属 source02，最新完整组合留集中 Gate；本族 106 XML＋212 PNG 跨配置逐字相同，XSD 结果为 101 合法／5 明确非法，零预期不符。未变 SDK 18／80、原生字形 16／190 的先前 Debug 回执保持原版本归属，实际合流消费者另验；技术／词法／未知字形及高音／低音／rest owner 默认位置的原件 Red→同件 Green、声音／源身份、锁与归档二进制见[验证](research/p1-lexical-20261214/conditional-technical/verification.md)。open-string 的 22 条 scope 改为明确 inside-piano 条件，所有 verification 原文保留，不泛标通过。font-size=0、ZERO 与集中 Gate 仍为独立后续；CA02 由下行独立工作包收口，不完成父任务。 |
| 无固定音高书写 · T1/T3 | 本轮接入[37 包内路径](research/p1-lexical-20261214/unpitched/final-source-01/paths.json)：13 生产文件、6 自包含测试及 18 原始 XML。SDK 保留 unpitched 原文与源引用，中立事实区分缺省中线／明确位置／无效声明；原生共用 staffStep、符头／符干／附点／符杠与附属记号。纯无音高谱沿既有 prepareWritten 显示，percussion 采用 G4 第二线参照；显式 accidental 可见但无 alter，不写入音高状态，preparePerformance 的 noPlayableNotes 保持。 | babb 基底最终 696 输入：SDK Debug 2 定义／34 实例，Native Debug 2／18、必要 Release 4／20，均 exit 0、0 skip／issue。Core 本族 7／38 分版闭环：matrix 的 5／30 通过，恢复／反复经审核纠正镜头及完整 source ID 后 2／8 通过，另有既有 4／4 回归；原 matrix exit 1／10 issues 保留，不改写成整轮全绿。原审计 Red、纯 written-only、显式 accidental 三组同件闭环，50 产品 XML 的 XSD 为 44 合法／6 预期非法；实际 Canvas／paper、完整演奏等值、锁、归档二进制及逐件输出见[验证](research/p1-lexical-20261214/unpitched/verification.md)。最后自有临时目录清理仅作已审小差量，不冒称新运行；ZERO 合流、集中 Gate 与父任务仍未完成。 |
| 多谱表／附加 ossia 与谱表尺寸 · T1/T4 | 本轮接入[85 路径清单](research/p1-staff-layout-20261214/integration-final/implementation-patch.json)：真实 part/staff 经 SDK、统一准入、中立布局、ScorePreparation 路由与滚动／纸面贯通，移除固定 upper/lower 合并。XML 缺省 1 与手工空模型默认大谱表分开；显式 0/1/2/3/4、增减／隐藏／恢复、双 Part、900% 与 65 线均保留源事实。属性、分组／小节线、跨谱连接及附属墨迹使用真实谱表锚点；高亮按实际活动事件手别，歌词及纵向符号按真实端点范围。 | 基于 7cd898d8 的最终 633 输入，选择性 19 定义／126 实例、0 skip／issue，162 PNG；14 条旧 golden 原 hash 全部通过，未重录预期。Rachmaninoff 全曲实际准备 1812 事件，第 45 小节四谱段通过原生滚动／纸面；全曲专业分页仍归 P2。原始 Red、同件 Green、前后源码／锁／二进制与复用范围见[验证](research/p1-staff-layout-20261214/verification.md)。五包外三文件只作既有 throws 传播及静态核对，不称 Host 整包已构建；最新组合完整 Debug／Release、Reference 与阶段门禁留给集中合流，不完成 T1/T4 或 P1。 |
| fidelity 几何 oracle 修正 · T3/T4 | 独立核验确认旧快照把琶音横向也乘纵向倍率，记录了 0.332541sp 的压扁字身；现有实现按字号保留 0.916sp 横宽，增加的 0.583459sp 实际左侧预留解释了 19 行归一化坐标变化。本轮仅修正这 19 行 expected，其余 89 行及严格相等断言不变，不改生产实现。 | 原冻结 633 输入加单文件预期修正，Debug 定向 4 定义／17 实例、0 skip／issue，84 张原生 PNG；复用既有横宽／真实 Frame 回归，30 个完整演奏事件的有序字节在单因子控制中相同。原 Red、独立审查、未舍入几何和完整身份见[核验](research/p1-staff-layout-20261214/zero-duration/geometry-control/verification.md)与[修正回执](research/p1-staff-layout-20261214/geometry-oracle/verification.md)。固定波浪周期与独立箭头的专业重排仍归 P2；不完成 P1 父任务或集中合流门禁。 |
| 零时长／局部 Part 来源顺序与状态 · T1/T3/T4 | 本轮接入[55 路径](research/p1-staff-layout-20261214/zero-duration/integration-final-source-02/receipt.json)：复用实际 measure occurrence、元素顺序与 Part 小节内偏移，中立投影保存完整真实小节范围，书写列、属性／谱表状态、连接及纸面选择沿同一来源位置；无 source 查询服从实际结构 Part 时钟。保留源 tick、Part 顺序与公开 current typed 编辑优先级；隐式左界／header 共用首内容来源，同列 Frame 排序稳定且不改变全局 bare-owner 查询。 | 在正式 d88149f3 基线上完成三方合流。698 输入的 source01 实际 Debug 选择性 SDK 72／151、原生 24／82、独立记谱 8／8、分类器 4／33，合计 108 定义／274 实例；其后 source02 的左界／同列排序小修另验受影响 6／26，同 prepared 8 帧的实际 PNG／raw RGBA 严格相同，均 exit 0、0 skip／issue。各版源、原始失败、完整退出／归档二进制及适用范围见[验证](research/p1-staff-layout-20261214/zero-duration/verification.md)，不将旧四轮冒称新版全套。P1 父任务、集中完整 Debug／Release／Reference Gate 仍未完成；续系统重复谱号与全曲专业分页归 P2。 |
| Gate 来源／属性／边界收口 · T1/T3/T4/T6 | 本轮接入 27 个包内路径：属性组保留完整末来源，反复进入查询显式排除当前点；SDK 保留 attributes 之前的进入状态，终端分组正确清除。实际小节线身份独立于可见谱线，各 Part 的进入／退出来源贯穿成员、锚点和编辑性尺寸；无小节来源的中立入口保持逐谱表默认线。删除重复 barline 来源回填，保留完整原端点与显式 none。 | 原 Gate 的 31 个来源相关定义及其后新增边界按实际版本闭环，完整失败、精确 oracle 审批与定向结果集中在[收口回执](research/p1-gate-source-fixes-20261214/verification.md)。两份旧基准经独立单因子证明后仅迁移正确的来源列／纸面居中结果；原严格等式、其余 13 个 macOS 像素基准及 visionOS 原件保留。此来源工作包已由 `8d9d8fe` 源码及 `cd7f9818` 索引提交正式接入。最终 711 输入在 be1ecaac 基线上静态合入测试扫描辅助更新，不能冒称已跑新组合；完整 Debug／Release、冷首次、Reference 与依赖 Gate 仍待执行，父任务保持进行中。 |
| 非共同小节边界 · T1/T4（定向闭合，待 Gate） | 本轮沿唯一 typed 小节打印布局贯通 SDK→中立层→共同书写地址；不同 Part 的独立中界、共同末界、打印继承、谱表／header 状态及纸面 owner 选择共用实际来源。原 tick、元素路径、零时长顺序与演奏事件保持；前置属性、共同拍号、多小节休止和编号消费各自真实锚点。 | 原 2:1 原件取得下谱伪线／截短的真实 Red，直接消费者另取得 5 个行为 Red；MR 纸面入口失败通过完整 notation owners 与实际休止覆盖组根修。固定 `710a8391` 来源索引合流后，748 输入的 Core Debug 9 定义／15 实例、MusicCore 2／2 全部通过；此前 `7bf6` 的 Piano 7／7 保留未变调用闭包证据。合法原件 XSD、分版日志／二进制、原生像素和独立审查见[验证](research/p1-noncontrolling-20261214/verification.md)。完整 Debug／Release、Reference 与依赖 Gate 仍待执行，不提前核销 T1/T4 或 P1。 |
| part-group 显示与组合 · T1/T4 | 本轮接入[17 路径冻结](research/p1-metronome-20261214/part-group/group-final-seventeen-paths.json)：group-name／name-display／abbreviation／abbreviation-display 与严格空元素 group-time 贯通 typed SDK→中立 GroupSpan→同一 Canvas／paper；复用 part label 分字体与 accidental runs，修正默认混排大小／基线和真实括号占位。嵌套、交叠、闭合后组号复用、筛选及 5→1→5 隐藏恢复保留原成员／源身份；异拍和局部变化不被首成员覆盖，声音不变。 | 基于 6382af4b 的最终 665 输入：SDK Debug 5 定义／40 实例，PianoNotation Debug／Release 各 10／29，Core Debug 31／121、受影响 Release 12／56，全部 exit 0、0 skip／issue；402 本族导出跨配置逐字相同，100 个产品 XML 均过 XSD，原 16 输入字节不变。共同拍号按可见组跨度确定大小，省略 scaling 与显式百分比的[实现裁定](research/p1-metronome-20261214/part-group/group-scaling-review.md)明确区分。原始 Red、实际纸页及 LilyPond 支持限制见[验证](research/p1-metronome-20261214/part-group/verification.md)；现行审查的 242 条 group 路径只是路由口径，按实际条件核销，不批量标 verified，不完成父任务、P2 分页或阶段 Gate。 |
| 钢琴逻辑乐器选择 · T1 | 本轮仅改分类器及新增回归：Primo／Secondo 不再自动生成左右手分组证据；同名 G/F 回退读取完整 typed staves 声明，稀疏、空声部或后增谱表不被误当单谱表。明确 RH/LH／Right/Left 的多谱表合同保持，原 XML／source IDs／手别不改写。 | 基于 14b7fa7f 的最终 666 输入，Core 选择性 Debug 19 定义／63 实例，exit 0、0 skip／issue；43 XML 均过 XSD，16 正控制的 source／routing／完整声音 hash 与基底相同，GROUP 48 实际导出逐字相同，真实 Under Pressure 选择与准备事实保持。原件 Red、错误新 oracle 的纠正及完整 projection 顺序问题的独立移交见[验证](research/p1-instrument-selection-20261214/verification.md)与[两源冻结](research/p1-instrument-selection-20261214/instrument-final-two-paths.json)。没有数值／优化／时序增量，Release 与全包回归留集中合流；不核销默认 brace 顺序、其他语义或父任务。 |
| 来源数值：坐标、字号、线宽与符号尺寸 · T1/T3/T4 | 本轮接入[28 个包内路径](research/p1-numeric-boundaries-20261214/final-source-01/owned-paths.json)：保留原生可表示的曲线／连线坐标、反向端点及宽跨度裁切；font-size／line-width／note-size 的 0 与缺省分开，局部正字号覆盖继承 0。共同缩放消除除零，零宽不生成 hairline；波浪正文复用原生 CGPattern，保留源 phase、字形与颜色。 | 已合流正式 ZERO e99d7e4d，原六件及新增数值族经过实际 SDK→中立→Canvas／paper 和完整声音对照。31 定义／97 实例的原 exit 1 保留；批准纸面像素 oracle 后单独 1／3 通过，其余 30／94 按唯一测试差量复用，见[最终证据](research/p1-numeric-boundaries-20261214/final-evidence.json)。规范裁定、原始 Red、独立审查与原生精度／性能边界见[验证](research/p1-numeric-boundaries-20261214/verification.md)。后续 Gate 数值补验修正零墨迹端点的来源准入与 staff-size=0 时正线宽的像素下限，显式线宽 0 仍无墨；三个遗留字号 oracle 经原始失败核对后单列合法 0。基于 5bbabadd 的 701 输入，Core Debug 8 定义／35 实例全部通过；173 个实际导出及新增 6 个 XML 的 XSD 回执见[补验](research/p1-gate-numeric-fixes-20261214/zero-boundaries-affected-green-01/verified-summary.json)。水平常数 Y 精确保留及等价像素扫描另经 cc2c0811 基底 Core Debug 4 定义／19 实例核销，44 张 PNG 与原件逐字相同；17 XML 的 XSD、独立微基准与适用边界见[后续核验](research/p1-gate-numeric-fixes-20261214/horizontal-clip/verification.md)；集中完整 Debug／Release／Reference Gate 及父任务仍未完成。 |
| 原谱音乐图示资源 · T1/T4，产品资源归 P4-T1/T5 | 本轮接入[17 路径冻结](research/p1-lexical-20261214/images/integrated-source-03/manifest.json)：独立 SDK 资源声明→中立图像事实→真实准备／重复关联→同一原生 Canvas／paper。MXL 复用既有有界读取；普通 XML 由调用者通过明确 imageResources 提供已授权字节，不自动访问 URI。原 URI／ordinal／owner 保留；准备结果按原 mark ID 留存资源、解码与尺寸失败。 | 基于32dcc707的658输入，SDK双配置各29 定义／70 实例（未变闭包复用），PianoNotation各8 定义／44 实例、Core各19 定义／70 实例，均exit0、0 skip／issue。原始图示、失败传播、零谱表及编辑括号均有真实Red→Green；实际编码／EXIF方向、全局尺寸、显隐恢复与演奏不变详见[回执](research/p1-lexical-20261214/images/implementation-receipt.md)。每图16 Mi解码像素上限；当前ImageIO不能解码SVG／PS。编辑括号复用共同路径；显式宽高优先、level size仅用于固有尺寸是实现裁定。图示 MXL 测试依赖的门禁补充见下文 P1-T5。P4授权副本／交换事务、App提示与集中Gate仍待后续，不完成父任务。 |

多谱表声明的派生分配在 preparation 一次准入，按结构最小字节的可证超限拒绝；这不保证整谱内存安全，也不把源尺寸静默压回 8 倍／64 线。
退化谱线沿原生绘制流程，仅合并连续同样式且对齐到同一像素位置的重合路径；源数量与样式保留，放大后重新分辨。
小规模旧绘制对照 36 对中，22 对 RGBA 相同，14 对墨迹 support 相同而 alpha 不同；这项退化绘制策略不宣称与旧重复叠加逐像素等价。

范围裁定按官方元素的乐器含义与实际钢琴源区分：eyeglasses、harmonic、arrow 纳入可见钢琴规则；damp/damp-all 的默认含义为竖琴制音，pluck/tap 为品格乐器指法／击弦，smear 为铜管符号，归非目标并保留源事实及已实现的共享字形输出，不据分类删除既有支持。
fingernails、snap-pizzicato、string、stopped/open/half-muted 及 open-string 的显示以明确钢琴原谱语境为条件，本包已实证 inside-piano 原件；open-string 不再无条件归非目标，22 条 contextual 路径保留原 verification。unpitched 的明确钢琴无固定音高书写由上表独立工作包接入；书写位置不赋予音高，显式 canonical 书写与器乐发声／手指动作分别处理。
link/bookmark/grouping 归来源／分析元数据；不自动生成可见记号。
数值 font-size=0 在 XSD 的 decimal 分支合法，呈现为空墨；局部显式正字号仍按源大小绘制。共同字体链以正常参考字号测量后缩放，避免原生 0 字号回默认；零线宽不发出描边，零 note-size 保留无尺寸事实。Schema 合法性、既有负值呈现策略及机器可表示范围分别判断，具体实证见上表来源数值工作包。
具体路径、规范链接、Red 和未测边界集中在[覆盖基线](research/p1-reference/coverage-baseline.md#current-scope-review)。

共享 Host 迁移已由 `9336d6aa` 交付，实际执行入口、冻结验证及原平台边界见 [P1-T6](#p1-t6)。
这一证明不覆盖后来加入的 XML／Point／Metronome 组合，也不代替全阶段视觉核销。

历史 F-91 纸面 ±1 RGB 已由 `6ba191b6` 的固定 2× opaque sRGB RGBX 路径修复；本轮完整回归与独立 paper 首次渲染复验继续通过，不再把它排为未修根因。
当前 `openingPages` 的重复访问印刷、续系统重复谱调拍信息及留白仍归 [P2-T6](plan-p2.md#p2-t6)；第 83 批纸面墨迹通过不等于专业换行／分页完成。
解析及渲染性能仍按同输入、同环境归所属阶段复测。各包可重叠研究、实现与审查，共享投影、布局及 renderer 由指定集成者排序接入。

每族先筛选现有规则索引及已知缺口，结合规范、实际入口和已通过证据制定覆盖矩阵。
将共享模型、解析分支、几何或绘制机制的规则集中处理；partwise/timewise、谱表/声部、源属性值、缺省、显隐、重复/恢复、跨界及异常条件按实际适用组合参数化验证。
用统一夹具和共同断言验证等价路径，存在不同处理分支或最终效果时补独立断言。
不为每种颜色、字号、谱号或 schema 路径重复启动完整构建、宿主测试和提交，也不为合并批次堆积无关功能。

先集中运行可复现缺陷的 Red，再实现并清理该族共享根因，执行定向 Green 与原生最终效果对照。
工作包交付前按共用选择性测试约定，验证所有受影响分支、共享入口和最终效果；完成适用的依赖门禁，并记录待合流回归。跨包全量及双配置回归由集成者集中执行，不作为每个候选的固定重复步骤。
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

- **cff979fc 后补充验收**：图示 MXL 原创夹具只向 NotationIntegrationTests 增加 ZIPFoundation 测试依赖；
  多谱表准备的原生内存准入只向 ScorePreparation 开放系统 os import。
  旧 checker 对两条合法入口分别有实际 Red；修复后 10 项选择性正反例通过，
  正式 make check:dependencies 完整检查 11 packages／36 targets、exit 0。
  Library、ScorePerformance、生产 archive／helper、AVFoundation 与人物引擎边界保持拒绝；
  未改变生产 package 依赖，也未重跑图示六轮渲染。
  原始退出与精确输入见[补充回执](research/p1-lexical-20261214/images/dependency-followup/verification.md)。

- **依据与位置**：沿用 [P0 依赖契约](plan-p0.md#responsibility-boundaries) 和 [实际架构](../../../docs/architecture.md)。核对 `Packages/*/Package.swift`、`Tools/PerformanceExport/Package.swift`、主 App 与 Roamer 测试工程的 package/product 引用。现有 `Tools/Build/check-spm-dependencies.py` 与 `Tools/Build/test-check-spm-dependencies.py` 已提供可重复执行的检查和隔离夹具；复用同一入口，不重拆包或另建检查器。
- 沿既有检查器核对真实 manifest、target/product 引用与源码消费，检查包级和 target 级有向无环、直接及传递依赖是否符合现行职责。区分正式 target、测试 target、离线工具和外部依赖；核对源码的直接/条件 import、重新导出及产品测试依赖泄漏，禁止 MusicCore 引入上层、MusicXML/PianoNotation 互相依赖、MIDIFile/MIDIIO 相互耦合，亦不得引入产品准备、宿主或接触求解。HappyPianistCore 对 PianoNotation 的依赖只允许用于集成测试，RoamerAutomation 只进入测试工程。新增模块或合理依赖变更须显式审查其职责及规则，不以关闭检查解决失败。
- **目标边界衔接**：当前门禁核对[已落地模块边界](../../../docs/architecture.md#target-package-boundaries)；[独立架构计划 P2-T1](../architecture-refactoring/plan-p2.md#p2-t1)已移除 MusicXML → MusicCore 依赖并收紧同一检查规则和正反例，不再保留该过渡例外。[P0 补充审查](audit-p0-package-independence.md)仅记录原阶段事实，不追溯改写，也不建立平行门禁。本任务不实施格式模型迁移；图门禁之外须按[独立能力验收](../../../docs/testing.md#independent-capability-acceptance)证明 SDK 能力保全，已有依赖图检查结果不替代此要求。
- **接入**：使用已有 `make check:dependencies`；现有 `make test:simulator` / `make test:device` 在构建测试前复用同一检查，独立 package 的阶段验收也运行该入口。违规输出包/target、具体边或完整循环路径并返回非零；manifest 解析失败或无法解析本地依赖不得静默通过。不要求启动模拟器、不新增运行时依赖、测试框架或平行规则文件；在 `docs/testing.md` 记录实际入口，不未经授权修改 GitHub Actions。
- **验证**：真实当前图通过；在隔离临时夹具中分别引入自环、双向及多级循环、无环但越层的边、传递反向耦合、未声明 import/重新导出、测试依赖进入生产及错误 product/path，均须准确失败；合法共享依赖、同一依赖身份被多入口使用、仅测试依赖、条件 import 与新增合规 target 不误报。覆盖 manifest 解析错误、缺失文件、重复身份及路径差异，确认单独命令与实际测试入口的退出状态一致。不得修改正在开发的真实 manifests 构造失败夹具。以后阶段修改依赖或新增包时运行同一检查，并在阶段审计核销。

<a id="p1-t6"></a>
### P1-T6 定位并解决历史标准图渲染差异

**标准图调查及 macOS 严格基准已交付；父任务仍进行中。**`1173ec744b484054cf56dceb4ca93f3d8a2fd395` 建立经独立审查的 macOS 严格基准，保留旧 visionOS oracle 与原断言。
同机、同字体、同 XML 的历史源码重放定位了谱首实际墨迹宽度引起的横移、小节线宽度变化及跨平台颜色差异；最初 `e477…` 的完整旧环境未复原，其唯一首失配根因及原平台复验仍归 R1，不能宣称旧 golden 已通过。
调查原件与失败见 [根因与复验记录](research/p1-golden/verification.md)，长期运行契约与命令仅维护在[记谱引擎验收](../../../docs/testing.md#notation-engine-acceptance)。

- **正式入口**：`GrandStaffNotationVisualGoldenIntegrationTests`、共享 `standard-visual.musicxml` 和 `visual-macos.golden.txt`。原 800×320 参数保留；另验完整双谱表的三宽度、明暗、1×/2×及真实 paper，共 14 条固定基准；没有自动重录或按 OS 版本跳过。
- **实际验收**：Debug／Release 各 3 次完整 suite（每次 3 定义／8 实例）与 3 次独立 paper 首次渲染。12 个进程全部 exit 0、无失败／跳过，共 54 实例、90 次固定比较和 180 次原生输出；每次同进程重绘逐字节一致。596 个冻结输入与两配置二进制身份保持稳定，见 [最终 live 回执](research/p1-golden/final-live-verification.json)。受影响四包完整 Debug／Release 与第 83 批一起复验。
- **证据边界**：上述回执只完成历史差异的可证明归属与当前 macOS 标准夹具的严格、可重复基准。夹具原有 G5 的 breve 书写与一拍 duration 各自保留，不能称为通常计量一致的实谱。独立 Verovio 与实际审图只支持该夹具；长曲、密集组合和同根因的适用视觉入口仍待核销，不能用 14 条标准基准或全包通过代替。
- **共享断言迁移已完成**：`9336d6aa` 将原 Host 60 个记谱定义中的 58 个迁入 `NotationIntegrationTests`，保留原参数、严格断言、夹具和实际像素；2 个 Host 专属定义保留。冻结组合 Debug／Release 各 475 定义／1,366 实例零失败、零跳过，包含迁移的 58 定义／66 实例及 13 源／39 sweep／44 张实际图；环境开关和媒体身份见[迁移验证](research/host-visual-migration-candidate/verification.md)。不重跑未变迁移来重复记功，也不以此证明后续源码组合。
- **剩余验收（沿用原契约）**：继续核销同根因涉及的滚动谱、纸面及实际演出谱面，覆盖 macOS Debug／Release、离屏实际画面、明暗主题、显示比例与视口、长曲和密集符号组合。当前 14 条 macOS 严格标准与历史 visionOS oracle 均保留；源书写事实、实际演奏事件和高亮关联不得退化。新增缺口先专项 Red→Green，再按共用选择性测试约定复验相关入口，阶段 Gate 集中运行受影响完整套件；visionOS 原平台专属复验归 R1，不能假称旧 golden 已通过。其他适用条件按既有验证约定单列，不将单一夹具或全包 Green 扩大为全部记谱质量通过。

## 阶段验收

- P1-T5 复用既有依赖边界检查及正反例验收；P2–P4 的依赖变更继续通过同一门禁，不另排重复实现。

- 以 P1-T1 的适用规则与真实样本为全集，按解析、投影、布局、渲染四层逐项核销；每个合法适用语义须有实际显示及与原谱对应的断言。新增合法项不再被静默丢弃。
- 覆盖 partwise/timewise、XML/MXL、UTF-8/UTF-16、不同 divisions、空/缺失/非法/超限输入、正常与极端音区/时值/密度、多声部/跨谱表、反复与切换、隐藏标记和显式覆盖；验证所有适用单项、边界及最大可行组合。稳定问题 Red→Green，并复跑同一 helper 的全部实际入口。
- 按[记谱引擎验收](../../../docs/testing.md#notation-engine-acceptance)运行所有受影响独立 package 及产品 package 的 macOS 完整测试，核对 MusicXMLTests、ScorePreparationTests、ScorePerformanceTests、PianoNotationTests、NotationIntegrationTests。现有 Host 中不依赖宿主的记谱断言按实际职责迁入上述测试层，保留夹具、参数、严格断言和实际像素；不复制实现或以纯几何替代绘制。真正依赖 AVP 宿主的断言留在原测试目标交 R1 集成验收，不把运行 App、`make test:simulator`、Roamer 或真机设为本阶段门禁。核对实际执行数、完整退出状态和未覆盖边界。
- P1-T6 的 macOS 标准夹具基准与 Host 共享断言迁移均已交付；父任务继续核销长曲、密集组合与同根因适用入口。`1173ec74`、`9336d6aa` 及各独占候选的回执分别绑定自身输入，正式合流后按新组合复验；旧 852 定义或迁移 475 定义通过不代替这些实际视觉条件。原 visionOS oracle 的补验归 R1。
- 本阶段记录精确的现有视觉不足，允许排版问题进入 P2，但不得把记谱语义遗漏留给 P2；同步 `docs/architecture.md` 与实际测试说明。未测项说明环境、原因、影响、替代证据、补验及是否阻塞。
