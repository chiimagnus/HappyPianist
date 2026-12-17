# P1-T1 对照基线与待核销规则

状态：真实曲谱对照及初步缺口定位已验证。尚未逐条完成 MusicXML 4.0 钢琴适用规则、属性组合及失败夹具的核销；P1-T1 仍为 in_progress。

<a id="current-scope-review"></a>
## 当前范围与证据边界

这是 P1-T1 的范围／证据维护，不是阶段 Gate。
正式已交付、独占候选和待合流工作分别记录在 [P1 当前任务](../../plan-p1.md#remaining-semantics)；旧批次通过不能证明后来加入的源码组合。
本轮只运行 macOS SwiftPM 与真实原生离屏绘制；下面 2026-12-10 的 Simulator 记录是保留的历史原件，不是当前执行入口。

### 上下文索引保持真实覆盖状态

`expand_schema.py` 是同一 JSON／TSV 索引的生成源。
2026-12-14 发现旧生成源会覆盖后来写入索引的 796 条历史 verification；已将 297 种不同说明按相同文本、共享文档根和精确后缀集合表达为 308 个不重叠选择器。
不使用通配扩大已验证子集。全部 7,070 条路径、kind/type/owner、声明和枚举保持不变；7,070 条 verification 逐字保持原值，未新增通过，也未回退已有证据。
JSON 与 TSV 逐行一致，再生成字节不变；回执及完整逐路径差异见 [index-verification.json](../p1-scope-audit-20261214/index-verification.json)，历史漂移见 [preexisting-generation-diff.json](../p1-scope-audit-20261214/preexisting-generation-diff.json)。

截至 2026-12-16，适用和条件适用范围内仍有 **2,843** 条上下文只归入语义族。
`family-routed` 只表示归属，`verified subset` 仅覆盖所列分支与输入。
上下文条数不能换算为功能数或通过率。相同分支可以共享参数化证据，每条适用路径仍须对应实际输入与断言。

| 范围分类 | 初始数量 | 当前数量 | 仅 family-routed |
| --- | ---: | ---: | ---: |
| applicable | 2,964 | 3,812 | 2,279 |
| metadata/layout | 1,452 | 1,542 | 1,296 |
| conditional | 1,752 | 716 | 564 |
| non-target | 656 | 754 | 754 |
| format/performance | 246 | 246 | 246 |
| 合计 | 7,070 | 7,070 | 5,139 |

### 精确证据关联

以下增量仅增加有界证据，保留已有记录及适用范围。具体输入、断言、生成一致性和未验组合以各回执为准。

| 语义与证据 | 新增路径 | 适用边界 |
| --- | ---: | --- |
| [和声、数字低音、编辑性小节线](../p1-contract-recheck-20261215.nJ8Ius/coverage-reconciliation-20261215.json) | 43 | 复用实际双配置断言 |
| [点记号](../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json) | 294 | 37 个绘制分支、两种文档形式，368 份 XML 通过冻结 XSD。只核对已断言的位置与颜色 |
| [音符力度和条件技术记号](../p1-contract-recheck-20261215.nJ8Ius/note-technical-coverage-reconciliation.json) | 49 + 57 | 双配置 87 + 72 份 XML 一致且通过 XSD，Core 依据 Gate5，未变 SDK 依据 Gate2 |
| [装饰音声音属性](../p1-contract-recheck-20261215.nJ8Ius/trill-sound/coverage-reconciliation.json) | 182 | 13 个宿主 × 2 种文档 × 7 个属性。130 份 XML 双配置一致且通过 XSD，验证原谱保真与滚动、纸面墨迹不变，未验证播放解释 |
| [点记号字号](../p1-contract-recheck-20261215.nJ8Ius/point-font-size/coverage-reconciliation.json) | 50 | 30 个分支 × 2 种文档 × 2 个谱表 × 4 种字号，480 份 XML 双配置一致且通过 XSD。核对滚动、纸面红色墨迹与演奏不变性。震音只覆盖单音和无定量 buzzRoll，保留原有 8 条证据 |
| [点记号红色墨迹与震音](../p1-independent-review-20261216/coverage-reconciliation.json) | 12 + 8 + 1 | 从上一批 480 份 XML 核实 112 份带显式红色和字号对照的输入。新增双文档震音坐标及 timewise 类型，核对单音、无定量与双音端点的实际归属和墨迹 |
| [书写移调](transpose-red-20261216/verification.md) | 16 | 两种文档形式，保留显式谱表、正负／小数半音、倍增方向与原元素地址，验证反复还原、同刻倚音和书写画面不变。不核销真实移调／倍增发声 |

单音震音初次修复前有 16 条渲染失败，另有 4 条探针宿主读取错误。
新批次双配置各 131 份震音 XML 通过冻结 XSD。滚动与纸面核对同谱、跨谱、局部字号覆盖零字号主体、带梁变更谱表尺寸及零端点、离屏位移等组合。
两个配置分别复核默认单音 84 条和双音 147 条墨迹记录，均与 Gate5 同配置一致。
旧索引中两条震音字号说明保留其批次边界，成对字号证据见本次[独立核查](../p1-independent-review-20261216/review.md)。
已对照的样式变化未改变演奏事件。其后定位到跨谱表双音震音的演奏端点未配对，本轮修复后按原谱和弦及展开访问关联声音成员。

MusicCore 的 `performedChordVisitTickBoundariesMatchExactlyAndRejectOverflow` 覆盖恰好相邻的时序边界、`Int.max` 及溢出拒绝。
HappyPianistCore 的 `doubleTremoloPlaybackFollowsEachSoundingMember` 覆盖 partwise／timewise、跨谱表和声音成员组合；`doubleTremoloPlaybackOnlyConsumesAdjacentVisits` 覆盖反复后只配对相邻访问；`doubleTremoloPlaybackHighlightsOnlyTheActiveVisit` 覆盖缩写重复小节与当前访问高亮。
`doubleTremoloPlaybackRejectsConflictsWithoutReplacingSources` 核对冲突时不生成替代脉冲并保留源音与诊断。
任意字体、颜色继承和混合极值仍需单独验证。

### 范围变更依据

初次范围审查的 2,306 行归属／说明变化、1,058 行 scope 变化和 1,132 行 task 变化仍按原回执保留，verification 变化为零。
CA03 补充将 open-string 的 22 行由无条件 non-target 改为 authored inside-piano 条件下的 conditional；原谱须明确开放弦／无节点触碰的零形书写，显示不推导音高或手指动作。
本次两轮实际生成及逐行核对见[生成回执](../p1-lexical-20261214/conditional-technical/scope-followup/generation-receipt.json)与[规则差量](../p1-lexical-20261214/conditional-technical/scope-followup/rule-validation.json)：其余 7,048 行完全不变，全部 7,070 条 verification 原文保留，不把范围修订批量计为可见规则通过。

| 从 conditional 调整的上下文 | 数量 | 依据与处理 |
| --- | ---: | --- |
| harmony／figured-bass | 420／232 | 原谱钢琴和弦标记及键盘数字低音属于可见语义，归 T4；[harmony](https://www.w3.org/2021/06/musicxml40/musicxml-reference/elements/harmony/)、[figured-bass](https://www.w3.org/2021/06/musicxml40/musicxml-reference/elements/figured-bass/)。fretted frame 继续单列条件，不据此生成伴奏。 |
| staff-details／part-symbol | 30／16 | 钢琴谱表定义与连接范围归 T4；[staves](https://www.w3.org/2021/06/musicxml40/musicxml-reference/elements/staves/) 所说双谱表是典型情形，未声明时为 1，不是两行上限。 |
| principal-voice／staff-divide | 30／28 | [主声部指示](https://www.w3.org/2021/06/musicxml40/musicxml-reference/elements/principal-voice/)与[分谱箭头](https://www.w3.org/2021/06/musicxml40/musicxml-reference/elements/staff-divide/)归 T4；symbol=none 的分析事实不补造可见方括号。 |
| eyeglasses／harmonic／arrow | 26／34／32 | [eyeglasses](https://www.w3.org/2021/06/musicxml40/musicxml-reference/elements/eyeglasses/) 是通用注意符号；[harmonic](https://www.w3.org/2021/06/musicxml40/musicxml-reference/elements/harmonic/)保留 natural/artificial 等书写区别；[arrow](https://www.w3.org/2021/06/musicxml40/musicxml-reference/elements/arrow/) 是通用技术箭头。显示义务不等于新增钢琴发声技术。 |
| link／bookmark／grouping | 56／20／14 | [link](https://www.w3.org/2021/06/musicxml40/musicxml-reference/elements/link/)与[bookmark](https://www.w3.org/2021/06/musicxml40/musicxml-reference/elements/bookmark/)是链接目标身份，[grouping](https://www.w3.org/2021/06/musicxml40/musicxml-reference/elements/grouping/)是分析分组；改归 metadata/layout，不自动生成可见记号或网络请求。 |
| damp／damp-all／pluck／tap／smear | 26／26／22／24／22 | [damp](https://www.w3.org/2021/06/musicxml40/musicxml-reference/elements/damp/)及[damp-all](https://www.w3.org/2021/06/musicxml40/musicxml-reference/elements/damp-all/)明确为竖琴；[pluck](https://www.w3.org/2021/06/musicxml40/musicxml-reference/elements/pluck/)与[tap](https://www.w3.org/2021/06/musicxml40/musicxml-reference/elements/tap/)为品格乐器；[smear](https://www.w3.org/2021/06/musicxml40/musicxml-reference/elements/smear/)为铜管。其器乐专属默认含义归 non-target；保留原始声明与已实现的共享字形输出，不删除现有支持。 |

### 合法原谱与实际 Red

Mutopia 的拉赫玛尼诺夫 Op.3 No.2 是独奏 Piano，原参考为 Bosworth 1896／Universal 1910，Petro Kostandy 2015 排版、CC BY-SA 4.0。
已实际读取下载 PDF 第 3 页图像：第 45 小节起同一 brace 内有上方两条 G 谱表、下方两条 F 谱表。
[官方来源](https://www.mutopiaproject.org/cgibin/piece-info.cgi?id=2033)、[原始 LilyPond](https://www.mutopiaproject.org/ftp/RachmaninoffS/O3/rach-prelude-op3-no2/rach-prelude-op3-no2.ly)、[来源与哈希](../p1-scope-audit-20261214/originals/sources.json)及[实际查看页](../p1-scope-audit-20261214/originals/rach-page-3.png)证明多谱表属于本 Feature 范围，不能从 GrandStaff 类名推断两谱表上限。
最小失败 XML 均为本轮原创，与参考原谱分开保存。

| 共同根因／任务 | 最小输入与实际结果 | 证据及边界 |
| --- | --- | --- |
| 多谱表／附加 ossia · T4 | 3、4、附加 ossia × partwise/timewise，下一小节恢复 2，共 6 例。SDK 额外 staff isPresent=true，中立 definition=nil；实际 items 仅 staff 1/2，staff 3/4 的 top 等于 staff 2，额外音符堆入下谱。 | [red-01](../p1-scope-audit-20261214/red-01/receipt.json)：1 定义／6 实例／18 issues，6 XML 均 XSD 合法、6 PNG。各格式对实际 RGBA 相同。 |
| 曲线独立控制点 caps · T3 | tied/slur × X/Y，共 4 例；2570 tenths X、650 tenths Y 应分别为 257、65 staff spaces，实际 endpoint control 为 nil；图像与删除该控制点的对照逐像素相同。 | [red-02 日志](../p1-scope-audit-20261214/red-02/test.log)，8 issues。源坐标为有限可表示值，±256／64 为独立拒绝分支，不属于 P2 自动排版。 |
| NoteLine 独立位置 caps · T3 | glissando/slide 的起止 default-y=650，预期解析位置 −65，实际为自动位置 5；与删除坐标的图相同。 | 同 red-02，2 实例／4 issues；DirectionLine／Ending 相近限界只有源码观察，尚未新增该边界 Red。 |
| 通用提示／技术符号 · T3/T4 | eyeglasses、natural harmonic、向上实心 arrow 三个合法可见声明，实际 marks=0、红墨迹=0、fallbacks 为空。 | 同 red-02，3 实例／3 issues；按各自源所有者交付完整类型化与原生链，不增加演奏事件。 |
| canonical 扩展 · T3/T4 | 空 other-technical／other-direction 显式 smufl=keyboardPedalPed，实际 marks=0、红墨迹=0。 | 同 red-02，2 实例／2 issues；不是字体缺字，也不重复已有 other-ornament／命名 accidental 支持。 |
| accidental 非法 token 诊断 · lexical/T3 | sharp、other、not-an-accidental 均指定 smufl=accidentalSharp。前两者 XSD 合法，后者故意非法；三者均有 357 红像素且图一致，但非法 token 没有 unsupportedAccidentalToken 诊断。 | 同 red-02，3 实例／1 issue。只断言非法来源应可追踪，不擅自规定显式有效 canonical 必须无墨迹；合法 other 已有支持。交原词法作者收口。 |
| 谱表有限尺寸／线数 · T4 | staff-size=900、scaling=900、staff-lines=65，各 1 例；SDK/Core 保留原值，实际被限制为 800%、800%、64。 | [red-03](../p1-scope-audit-20261214/red-03/receipt.json)：1 定义／3 实例／3 issues，3 XML 均 XSD 合法、3 PNG。900% 是有限尺寸边界；65 线仅用于验证表示／资源边界不静默改写，不能冒称常见钢琴写法。 |
| 既有 metronome 播放换算 · T4 | quarter + tied eighth = 80，旧 finalizeMetronomeTempoIfNeeded 实际 quarterBPM=40，正确为 120；子 beat 覆盖状态且单位表不完整。 | [原 XML](../p1-metronome-20261214/legacy-tied-rate.musicxml)、[原 SDK 输出](../p1-metronome-20261214/grammar-and-legacy-sdk.log)。新显示候选未修改旧播放解释，不得据显示通过核销。 |

本轮三个独立 Debug 运行共 6 定义／23 实例／39 issues，均编译成功、测试以预期 Red exit 1 完整退出；不是编译失败。
共有 29 份 XML／29 张真实 PNG；28 份正向 XML 通过冻结 XSD，唯一非法 accidental 对照按预期校验失败。
探针解析真实 XML 并经过 SDK、中立映射和原生 renderer，但使用 `makeTestScorePerformancePlan` 提供最小计划；没有覆盖实际 ScorePreparation 的乐器筛选、手别／角色路由及完整产品准备链，后续作者必须补齐这些真实消费者的 Green。
五个最小 package 的冻结来源为当时 `9336d6aa` 工作树及记录在 manifest 的候选改动，原 613 输入和每次探针版本均保存哈希；不能当作 Point 或 XML 最终候选的验收。
三个运行前后输入不变，实际 Core 锁 SHA256 为 `799dd6ca489f41a97c719da3cdacfe743c21ff27ce3e348983e77851abd22f6c`，实际 ZIPFoundation 为 0.9.20／`22787ffb59de99e5dc1fbfe80b19c97a904ad48d`。
[统一探针源码](../p1-scope-audit-20261214/ScopeAuditProbeTests.swift)、各 red 目录的 command／test.exit／source-before／source-after／receipt 和 [probe-summary.json](../p1-scope-audit-20261214/probe-summary.json)保存复现入口与身份；这些 Red 尚未由本次范围审查修复。

后续来源数值工作包已接续上表曲线／NoteLine 的原六件，并补齐 DirectionLine／Ending、反向端点及合法零值的实际产品链对照；完整源身份与声音保持。上表原始失败和 39 issues 不改写，分版结果、独立审查及集中 Gate 边界见[最终证据](../p1-numeric-boundaries-20261214/final-evidence.json)与[验证](../p1-numeric-boundaries-20261214/verification.md)。

### 当前适用条件与交付边界

- 多谱表／ossia 已按实际 XML 缺省 1、显式 0/1/2/3/4、增减／隐藏／恢复、双 Part 和跨谱连接进入产品准备及原生滚动／纸面；中立手工空模型仍有默认大谱表。分版验证见[多谱表回执](../p1-staff-layout-20261214/verification.md)与[来源定位回执](../p1-staff-layout-20261214/zero-duration/verification.md)，后续来源／边界收口及集中 Gate 以[当前工作包](../../plan-p1.md#remaining-semantics)为准，不把上述历史 Red 改写成当时已通过。
- `fingernails`、`snap-pizzicato`、`string`、`stopped/open/half-muted` 及 `open-string` 的原创 inside-piano 原件、SDK／准备／Canvas／paper 与具体限制见[条件技术回执](../p1-lexical-20261214/conditional-technical/verification.md)。弦号、零形空弦和 canonical 不产生音高或动作。`unpitched` 已保留缺省中线、明确位置和无效声明的区别，并覆盖纯书写消费者，见[无固定音高回执](../p1-lexical-20261214/unpitched/verification.md)；未声明 display position 不等于无效。
- [image](https://www.w3.org/2021/06/musicxml40/musicxml-reference/elements/image/) 的已授权字节、资源／解码失败、尺寸、恢复及实际 Canvas／paper 已由[图示回执](../p1-lexical-20261214/images/implementation-receipt.md)记录。P1 不自动访问 URI；曲库导入／交换的授权副本、资源事务和 App 提示仍归 P4-T1/T5，不以记谱测试代替产品资源验收。
- [font-size](https://www.w3.org/2021/06/musicxml40/musicxml-reference/data-types/font-size/) 的 decimal 分支接受 0；来源数值工作包已实证全局 0 无墨、局部正值覆盖及缺省／零值／恢复。font-size／line-width 的负值不因 renderer 边界而称 XSD 非法；机器可表示性与实际生成成本仍有边界，完整组合 Gate 尚待执行。
- `non-controlling` 非共同小节边界已沿 typed 小节打印布局贯通 SDK／中立层与实际排版消费者。合法不同 Part 的 2:1 原件取得真实 Red→Green，恢复共同界、零时长 owner、打印来源、前置属性、共同拍号、多小节休止及纸面编号的分版实际验证见[NC 回执](../p1-noncontrolling-20261214/verification.md)。本项归 P1-T1/T4；完整组合 Gate 仍待执行，不将定向通过或 P2 专业分页职责代替阶段核销。
- 音符附属力度、principal-voice/staff-divide、harmony/figured-bass 及 canonical 的当前实现与有效证据入口统一见[语义工作包](../../plan-p1.md#remaining-semantics)。上列已交付语义族不等于全部属性组合通过；family-routed、单例 XSD 或全包 Green 都不自动重标 verification。

本次只纠正生成源中的现行说明并同步 JSON／TSV；全部 7,070 条路径、分类、声明、枚举与历史 verification 保持不变。
生成前后逐字段核对及两次重生成一致性见[说明核验](../p1-gate-source-fixes-20261214/documentation-proposal-01/scope-validation.json)。
`schema-contextual-summary.txt` 保留为旧 stdout，当前计数以 JSON 的 counts 为准，不以历史统计覆盖现行索引。

## 冻结证据（2026-12-10 历史记录）

- `schema-sha256.txt`：W3C MusicXML v4.0（799e2defb2ece0ae7bafe08dcbcac25b2c631d53），主 XSD 及两个 import。原件位于 .build/piano-notation-engine/p1-reference/schema/；xmllint --nonet 校验，使用本地 catalog。
- `schema-inventory.json`：2,303 条声明、引用和枚举记录，含 480 个具名 element 声明、341 个具名 attribute 声明；保留所属类型和出现位置。没有将同名元素合并成同一规则，也没有将原始声明清点视为支持矩阵；group/type 引用尚待展开及逐项审查。
- `reference-results.json`、`render-reference.log`：Verovio 6.4.1-fbe8f46，12 份输入、43 页 SVG；11 份 XSD 合法。真实输入共观察到 144 种元素路径、85 种属性路径（含旧非法夹具，仅作观察记录）。4 份用户私人曲谱、派生画面与本地路径不提交。
- `native-results.txt`、`native-summary.json`、`native-reference.log`：visionOS 27.2 Simulator，10 份输入均走 PracticePreparationService 产品链路，13,585 个 source notes，34 个真实 SwiftUI Canvas 输出；没有 source-only fallback。定向 Swift Testing 2/2 通过，`p0-regression.txt` 与 P0 的 40 行冻结指纹逐字节一致。
- 原生画面：.build/piano-notation-engine/p1-reference/native-images/<输入 SHA256>-<tick>.png；独立引擎：rendered/<样本名>/page-*.svg、converted.mei、schema-validation.txt；CairoSVG 复核图位于 comparisons/。图像输出本身不是语义正确性的断言。

| 样本 | 原始 note | 原始 wedge | Verovio 页 | 原生解析 wedge | 原生发夹 |
| --- | ---: | ---: | ---: | ---: | --- |
| 私有 04f98b09eb01 | 2712 | 0 | 6 | 0 | 不适用 |
| 私有 387a7a9f2b5d | 351 | 0 | 2 | 0 | 不适用 |
| 私有 e610f8eab451 | 1738 | 0 | 4 | 0 | 不适用 |
| 私有 eb40e0f61405 | 2240 | 0 | 4 | 0 | 不适用 |
| 萨蒂演奏版 9afe42693249 | 338 | 24 | 2 | 24 | 0 |
| 萨蒂原版 d589f95df335 | 338 | 24 | 2 | 待同版原生探针 | 待验 |
| 巴赫 BWV779 | 615 | 0 | 2 | 0 | 不适用 |
| 肖邦夜曲 B49 | 895 | 108 | 4 | 108 | 0 |
| 肖邦幻想即兴曲 Op66 | 3094 | 110 | 9 | 110 | 0 |
| 德彪西阿拉伯风格曲 No.1 | 1591 | 82 | 6 | 82 | 0 |
| 旧 NotationFidelityPiano | 39 | 0 | 1 | 既有专项测试，非本轮探针 | 不适用 |
| 原创 extreme | 11 | 5 | 1 | 4 | 0 |

两版萨蒂不能以相同音符数量替代版本身份。公开乐谱来源、许可、原件哈希见测试资源 NotationFidelity/ReferenceScores/README.md。原版路径为 website/prototype/scores/satie-gymnopedie-1.original.musicxml；演奏版位于 R1Reference。

## 首轮规则族审查

规范以 [MusicXML 4.0 元素参考](https://www.w3.org/2021/06/musicxml40/musicxml-reference/elements/) 和冻结 XSD 为准，字形以 [SMuFL 1.3](https://www.w3.org/2019/03/smufl13/) 为准。下表是已定位的职责和证据，不是完整的逐属性核销表。P=MusicXML 格式事实，F=MusicCore/产品书写投影，G=几何布局，R=绘制；未核实的细项不得标已支持。

| 规则族 | 当前 P / F / G / R 结论 | 已有证据、待核销范围 | 后续 |
| --- | --- | --- | --- |
| partwise/timewise、MXL、part/instrument、division、基本结构 | 基础读取及独立包已支持；具体组合仍需分类 | P0 MusicXMLTests 与真实曲谱、MXL 新样本；XSD 校验不等同产品可演奏性 | T1 继续核销 |
| 音符、休止、和弦、staff/voice、backup/forward、基本时值与附点 | 基本路径存在，完整属性与组合待证 | 真实曲谱 13,585 源音符事件保留；十四类时值和既有 golden；合法缺省 type、特殊 notehead、cue、隐形与音色/音高边界需分别验证 | T3 |
| [wedge](https://www.w3.org/2021/06/musicxml40/musicxml-reference/elements/wedge/)、编号/scope/offset/continue/placement/spread/niente/line-type/default-relative 坐标 | P 部分；F/G/R 缺失 | recordWedgeEvent 仅 start/stop，continue 落入默认 nil；原始 voice 未保留，样式信息没有完整事实载体；ScoreNotationProjection.Mark.Kind 无 wedge。萨蒂 24→24→0，extreme 5→4→0；不同 scope、边界、反复需要逐一失败断言 | T2 |
| 音符类型与符头、临时记号、提示升降号、cue/grace/多附点 | P/F/G/R 部分 | extreme 明确 diamond、cautionary/parentheses；原生 unsupportedNoteheadToken=1，未绘制菱形，普通升号未带括号；须避免将特殊合法记号解释成普通音符或非法输入 | T3 |
| tied/slur、tuplet/time-modification、stem/beam、跨谱表、feathered | 基本事实/曲线/符杠存在，样式、组合、端点未核销 | 原生肖邦夜曲 slurs、幻想即兴曲 tuplets、复调 Bach beam 均有几何，不能以数量代替对应关系；旧夹具 XSD 非法顺序，需建立合法版本及嵌套、跨界最小夹具 | T3 |
| articulation、ornaments、trill/turn/mordent/tremolo、arpeggiate、fingering/替换、fermata | P/F/G/R 部分 | 夜曲 unsupportedArticulation=4、unsupportedPerformanceNotation=8；幻想即兴曲 unsupportedPerformanceNotation=10。recordPerformanceNotation 可保存属性但显示存在 fallback；原谱 tr 未显示。需定位到每个源元素与 glyph/区间 | T3 |
| dynamics、words、metronome 与 sound-only | 部分 | recordDirectionDynamicsMarkIfPresent 对有限力度映射；已有 tempo/text mark；组合力度、附点节拍、可见/隐藏和仅声音指令仍需分别证明 | T4 |
| pedal 与 octave-shift | 部分 | 夜曲 P 159 pedal events、6 octave shifts；F 有 77 pedalStart、82 pedalStop、无 octave-shift marks。不能把 159 个播放边沿等同于 159 个源可见记号。线式踏板、sostenuto/una corda、continue 和八度线缺口 | T4 |
| repeat/ending、导航、barline、key/time/clef、弱起、系统提示、显式书写布局 | 部分 | 萨蒂有 ending/repeat marks，基础小节线和谱号存在；须核销跳转后源身份、复合变拍、非普通 barline、显式 placement/style/print-object；滚动窗口和分页源提示需分开 | T4 |
| 非钢琴目标（如弓弦/吉他专属奏法、打击乐器专属记谱） | 候选非目标，不等于可以静默丢弃复用的通用记号 | 逐个 XSD context 审查适用性，保留共享的音乐书写语义；不将非目标混入钢琴覆盖率分母 | T1 继续核销 |
| 非法输入与合法但未支持 | 必须分别分类 | 旧 NotationFidelityPiano.musicxml XSD exit=3：fermata placement 不允许，三处 time-modification 在 staff 后出现导致元素顺序非法。保留旧行为/指纹；后续新增合法对应夹具，不将其当规范 oracle | T1/T3 |

## 逐段观察与成本

以同一输入及源小节号对照，不以整个页面像素相等作为目标。

- 萨蒂演奏版：独立引擎第一页 5–7 小节可见 pp 至 p 之间发夹；原生 tick=49920（第5小节）可见力度与踏板，但没有该发夹，原生源数据中已存在 24 个事件。独立引擎两个页面总计 15 个 hairpin SVG group（跨系统拆分可能重复），不可直接认作 15 个源区间。
- 肖邦夜曲：独立引擎第一页第5小节有 tr、渐强/渐弱、线式踏板；原生 tick=69120（第5小节）无 tr/发夹，原有 Ped. 文字与低声部符杠重叠，显示了异常超长符干。缺失属 T3/T4，碰撞与几何属 P2，需专门定量验证。
- extreme：原生 tick=0 和独立引擎第一页包含第1小节的 C8/A0；两者均画加线，但原生发夹丢失；第3小节钻石符头/括号升号未完整显示。独立引擎对上方 niente/span 样式也并非可靠真值；规范和原始 XML 优先。
- Verovio 转换日志有 pedal temporal order、slur/hairpin 警告；存在部分事件丢弃。第二引擎在本机 PATH 与 /Applications 未找到 MuseScore/LilyPond，本轮未安装或完成第二引擎复核。
- 原生十份曲谱的单次独立 parse 1.46–310.49 ms、产品 prepare 2.36–3866.84 ms、布局预计算 1.04–1023.39 ms；34 个滚动锚点生成 presentation 0.10–11.08 ms，光栅与 PNG 写入 10.35–40.42 ms。800 pt 宽、320 pt 初始视口，导出完整 549–696 pt 高度，Bravura 1.392。Simulator Debug、单次采样，不代表帧率或真机预算。
- Verovio 参数 Bravura、scale=70、2100×2970 页、auto breaks、无页眉页脚、xmlIdSeed=1；每页 SVG 时间与 native scroll/raster 的工作量不同，不能直接算加速比。CairoSVG 2.8.2 用于实际 SVG 复核（本机 sips 输出三张相同空白图，ImageMagick 缺 Ghostscript；均未采用为证据）。参考截图不是 Roamer 的 App 窗口截图。
- 决策：暂保留独立 SwiftUI 原生引擎，成熟引擎用于参考而非运行时。当前已发现的信息丢失可由现有职责边界修正；未证明把 Verovio 移植到 visionOS 的许可、接入、交互和性能成本合理，不引入正式依赖。完整碰撞计数和多轮滚动性能仍待核销。

## 复现

从仓库根目录执行；原始 XSD 及 license 文件、研究工具和私有证据均仅本地。Verovio 轮子 hash 锁在 requirements.txt（macOS arm64 CPython 3.12）；raster-requirements.txt 记录另一个仅用于图片核对的隔离环境版本。

```sh
d=.build/piano-notation-engine/p1-reference
r=.github/features/piano-notation-engine/research/p1-reference
uv venv --python 3.12 "$d/venv"
uv pip install --python "$d/venv/bin/python" --require-hashes -r "$r/requirements.txt"
# 从 w3c-cg/musicxml 799e2defb2ece0ae7bafe08dcbcac25b2c631d53 的 schema/ 取三个文件
(cd "$d/schema" && shasum -a 256 -c "../../../../.github/features/piano-notation-engine/research/p1-reference/schema-sha256.txt")
"$d/venv/bin/python" "$r/render_reference.py"
```

原生用 HappyPianistAVP scheme；确认目标是现有 visionOS 27.2 隔离 Simulator。启用 NOTATION_REFERENCE_PROBE 和 NOTATION_BASELINE_PROBE（含 TEST_RUNNER_ 前缀用于 test host），定向运行 notationProfessionalReferenceProbe() 与 notationRealScoreBaseline()，xcodebuild 配置与完整结果见 native-reference.log / native-summary.json。原探针跳过时不计通过。

## 未完成及后续执行顺序

1. 展开全部 XSD 引用、逐条明确钢琴适用规则与组合，将初步矩阵落实到最小合法失败夹具、规范依据及四层断言；已有 raw inventory 不等于完整覆盖率。
2. 同版萨蒂原版原生对照、旧非法夹具合法对应版本；补齐第二引擎争议对照条件、完整密集段碰撞与重复滚动采样。
3. T1 核销后按既定 T2/T3/T4 顺序修复；不提前改演奏事实，不更新 golden 掩盖失败。P0 历史视觉 golden 和长谱性能波动依然保留原始证据。

## 第二轮：上下文规则展开、同版复核与可执行 Red（2026-12-10）

本轮仅变更测试、测试资源及测试说明，正式演奏/记谱实现和旧 golden 未变。

- 规范：`expand_schema.py` 解析冻结 MusicXML 4.0 XSD 的 partwise/timewise 根及其组、类型和属性组引用，`schema-contextual-uses.json/.tsv` 共 7070 条上下文记录（1284 元素、5786 属性）。初步归属：2964 适用、1452 元数据/布局、1752 条件适用、656 候选非目标、246 格式/演奏；未解决的本地引用为 0。重复结构及共享属性有不同上下文，因此不以这些记录直接计算钢琴功能覆盖率；候选非目标需核对具体适用性，导入的 xml/xlink 类型约束由 xmllint 核验。每条尚未经 P/F/G/R 精确断言的记录仍标注 family-routed，不等于支持。
- 新增原创合法 note-semantics 与 direction-semantics；前者替代旧非法夹具作为新的规范输入而不修改旧行为基线。20 个单规则控制变体、两份萨蒂完整去 wedge 控制均通过 xmllint schema。控制仅用于独立观察，不改正式曲库。
- Verovio 6.4.1 扩展至 14 份/45 页，13 份合法，唯一旧非法历史夹具保留。新增两个语义夹具均独立加载/渲染成功；见 reference-results.json、render-reference-expanded.log/exit；初次记录另存 reference-results-initial.json。
- 第二引擎：官方 LilyPond 2.26.0 macOS arm64 CLI，隔离于 .build，不新增产品依赖。下载 URL、实际 SHA-256、版本、输入指纹、转换/渲染日志和退出状态见 lilypond/；SHA-256 为本地下载文件摘要，不冒充发行方签名。使用 musicxml2ly --no-page-layout 与 lilypond --svg -dno-point-and-click；原版萨蒂、演奏版、extreme 三份转换和渲染均退出 0。两版萨蒂仍有 negative skip/休止冲突警告。肖邦夜曲转换退出 0、渲染退出 1（跨 voice slur 及 beam bounds 问题），虽生成 SVG，不算成功验收。字体采用 LilyPond 自带 Emmentaler，原版/极端图实际目视确认发夹、菱形符头和括号升号，但 extreme 下方虚线/消失端样式并非完全忠实。规范与源事实优先，不用任一外部引擎替代 oracle。
- 原生实际运行 reference-sweep 退出 0、Host 1/1，13 份全部走产品准备链（含两版萨蒂及新夹具），共 13945 个源音符、44 个视口画面哈希。两版萨蒂各 24 个方向事件的测度编号、源序号、类型、staff、number、occurrence 逐一核对通过。三宽度 480/800/1200 pt，各小节起点重复三次，共 7155 次 presentation 布局采样：各曲/宽度中位数范围 0.058–11.357 ms、p95 0.059–11.728 ms、最大值 0.060–13.271 ms。仅对同谱表不同起点的可见符头近似矩形检查，候选重叠 0；不包含符杠、方向文本、长记号、实际字形轮廓碰撞，不能宣告全谱无碰撞。Simulator Debug 布局时间不代表真实刷新率。见 native-sweep-results.txt、reference-sweep-summary.json。
- 规范 Red：20 组单规则对照中 19 组不符预期（18 组该变却不变，隐藏延长记号该不变却变化）。sostenuto 去除记号后虽有图像差异，直接控制器断言证实源 .sostenuto start/stop 均未保留，不计正确支持。额外六项直接断言失败：extreme 五端点仅四个、唯一源 ID 仅四个、voice 丢失；菱形符头 glyph 缺失、quarter-sharp glyph 缺失、sostenuto 控制器缺失。两版萨蒂各 12 个发夹区间逐一在中心 tick 实际绘制，保留所有音符事件的对照去掉 24 个 wedge-only 方向，24/24 源/控制像素完全相同，全部 Red。共 49 个预期失败断言；旧五曲两模式 40 个基线行 cmp 0，原探针实际 passed。对照差异只能作为可见性下限，后续必须验证源语义、区间、精确位置、样式、截取与实际墨迹，而非单凭哈希不同。
- 任务归属：T2 发夹端点、scope、编号、跨界、样式；T3 特殊符头、升降号、装饰音、fermata 样式、指法替换、beam fan、tuplet 比例、grace slash、cue、非琶音、休止位置；T4 力度 sfz、速度括号、八度线、踏板控制器和线式、双小节线、common 拍号、隐藏记号。合法缺省 note/type 与现行拒绝缺省书写时值的规则存在冲突，T3 需明确保留缺省事实或诊断/推断策略，不偷改原演奏解释。P2 负责实际记号碰撞与几何验证。
- 选型不变：外部引擎暴露导入和样式误差，尚无证据支持承担新运行时、许可及平台成本；继续使用现有独立原生记谱边界。

**P1-T1 仍进行中**：上下文索引及已知失败族已有实证，尚未把所有适用项、枚举取值和合法组合逐条映射到最小夹具及 P/F/G/R 核销；待补完整记号碰撞、偏移、重复/跨谱表及异常输入等。不得以索引行数、预期失败或有限符头测量冒充完成率。真机交互、长期性能和历史视觉 golden 仍待对应阶段。未提前实施 T2。

最终独立 reference-final 定向 1/1、退出 0；44/44 原生画面哈希与 sweep 一致，PNG 已复制到 .build/piano-notation-engine/p1-reference/native-sweep-images/。Red 复验退出 65（1 通过/3 失败的顶层测试、49 个失败断言），预期失败与独立绿色运行分开记录。

## 第三轮：已实施规则的核销证据（2026-12-10）

以下为同一冻结基线后的增量，不修改初始 Red 或原生对照结果。

| 规则子集 | P/F/G/R 验收与证据 | 仍需核销 |
| --- | --- | --- |
| 发夹 | T2 完成，59d840fc；原 24 萨蒂区间 Red→Green，scope/端点/continue/反复/裁切与非法样式均见 [验收](../p1-wedge/verification.md) | P2 其他记号碰撞及分页 |
| 符头与临时记号 | 92887686；原 diamond、quarter-sharp 断言与提示括号 Red→Green，15 类符头、40 类临时记号及提示/编辑身份，见 [验收](../p1-note-symbols/verification.md) | 剩余适用 SMuFL、显式源样式及组合 |
| 延长记号 | 45d23c97；形状/朝向两个原 Red→Green，八类双向三视口，见 [验收](../p1-fermata/verification.md) | 源位置、颜色、字体、barline 及碰撞 |
| 局部装饰音 | b5b2e639；原 trill Red→Green，常用八类双位置三视口；源隐记号原 Red 转 Green，演奏独立，见 [验收](../p1-point-ornaments/verification.md) | 辅助临时记号、复合/长/延迟装饰音、震音及跨音连接 |
| 休止位置 | 29e0823d；原 rest position Red→Green，210 组位置、谱外加线及整小节附着，见 [验收](../p1-rest-position/verification.md) | 多小节休止、源样式及避碰 |
| 倚音斜杠 | 0fe08dc6；原 grace slash Red→Green，反复身份、可见符干、上下字形、独立/连杠及三视口 12 组墨迹，见 [验收](../p1-grace/verification.md) | 复杂碰撞 |
| cue 与尺寸 | 实际 cue 静音 Red→Green；缺省/显式尺寸独立，八种导入组合、反复、32 组混合和弦、20 组墨迹对照，纠正原探针错误缺省假设，见 [验收](../p1-cue/verification.md) | 复合符号碰撞、显式排版尺寸策略 |

| 连音组比例 | 原比例 Red、隐藏数字和独立显示比例 Red→Green，9 种数字／单位组合、14 类字形、22 组实际墨迹、反复与超宽标签几何，见 [验收](../p1-tuplet/verification.md) | 嵌套及异常端点、隐藏 notations 与源样式完整矩阵 |

| 非琶音 | 879ac792；原 Red→Green、跨谱表、同编号复用、反复、7 组墨迹，见 [验收](../p1-nonarpeggio/verification.md) | 完整样式及复杂碰撞 |
| 替换及备选指法 | 原 Red→Green、隐藏、异侧、反复身份、10 组墨迹，见 [验收](../p1-fingering/verification.md) | 完整源样式及复杂指法排版 |

| 羽状符杠 | 合法三层符杠 Red→Green；展开／收拢／中途方向／none，反复、裁切、27 种方向组合、19 组实际墨迹比较，见 [验收](../p1-feathered-beam/verification.md) | 跨小节出现身份、隐藏源成员及复杂排版 |

| 跨小节符杠出现 | 两级跨小节／跨谱表、隐藏首成员、反复及不连续跳转、6 组源／双控制墨迹，见 [验收](../p1-beam-occurrence/verification.md) | 复杂符杠排版与碰撞 |

| 嵌套连音组 | 同侧／异侧／隐藏外层、两次反复、稳定裁切层级、18 组源／控制墨迹，见 [验收](../p1-nested-tuplet/verification.md) | 括号与符杠碰撞、异常端点和完整样式矩阵 |

| 单音震音 | 0–8 道、无定量 SMuFL、隐藏、无符干／连杠、反复、84 组源／控制墨迹，见 [验收](../p1-single-tremolo/verification.md) | 双音震音、完整源样式及复杂避碰 |

| 双音震音 | 0–8 道、源和弦配对、隐藏、跨谱表、反复/截断、162 组布局及 147 组实际墨迹，见 [验收](../p1-double-tremolo/verification.md) | 零时值倚音、完整源样式及复杂碰撞 |

| 奏法、呼吸与切断 | 22 种声明、20 类书写语义、显式方向和位置、隐藏、反复、音符及休止附着、330 组实际墨迹，见 [验收](../p1-articulations/verification.md) | 完整源样式、线式/扩展奏法及复杂碰撞 |
| 辅助及独立临时记号 | 40 种标准字形、源归属与身份、显式位置/尺寸/双括号、隐藏/反复/休止；544 组墨迹及 457 份 XSD，见 [验收](../p1-ornament-accidentals/verification.md) | other/SMuFL 扩展、完整样式与 P2 复杂碰撞仍待核销 |

| 扩展局部装饰音 | 40 种真实字形、32 种新增形状、45 个受支持源声明、隐藏/反复、270 组墨迹及 184 份 XSD，见 [验收](../p1-extended-ornaments/verification.md) | 跨音连接、完整样式与 P2 碰撞 |

| 复合波音与延迟回旋音 | 36 波音修饰、8 回旋音组合、7 组合笔画、反复、隐藏、辅助临时记号、264 组实际墨迹及 180 份 XSD，见 [验收](../p1-compound-ornaments/verification.md) | 跨音连接、完整源样式及复杂碰撞 |

| 跨音连接线 | 滑奏/滑音/延伸波形线、84 种多段线字形、跨谱表、编号复用、反复、源样式及裁切；627 组最终实际墨迹、424 份 XSD，见 [验收](../p1-note-lines/verification.md) | 小节线 continue、同 tick 倚音端点、完整源字体样式、P2 光学接缝与复杂碰撞 |

| 扩展标准及命名符头 | 十种新增标准形状、158 种独立命名符头、103 种新增字体字形、834 组实际墨迹及 287 份 XSD，见 [验收](../p1-extended-noteheads/verification.md) | cluster/rectangle、notehead-text、完整源样式及 P2 符干锚点 |

| 符头与变音符书写颜色 | 11684d21；独立 RGB/ARGB、透明度、反复与播放高亮，451 份 XSD、90 次原生颜色渲染，见 [验收](../p1-written-colors/verification.md) | 完整字体及位置样式 |
| 矩形与共享音簇 | c002f517；同一和弦兼容成员共享跨度、原生几何、空实、括号、色彩及高亮，50 份 XSD、114 次原生绘制，见 [验收](../p1-primitive-noteheads/verification.md) | 专业锚点及避碰 |
| 命名音簇 | 41a9bdd3；40 个名称、固定音程、八族组件、透明度及高亮，60 份 XSD、隔离 Host 6/6，见 [验收](../p1-named-clusters/verification.md) | 并行 R1 工作树整合验收、专业锚点及避碰 |
| 符头内文本 | 89b4d47c 事实层；8 种导入组合、MusicXML 45/45；基础原生文字与变音符路径、短长标签、两次反复、84 次原生绘制，Core 516/516、PianoNotation 66/66、隔离 Host 7/7，64 冻结指纹一致。128 个新格式控制通过 XSD；第25批多行、justify、旋转锚点、14种包围形状，Core 517/517、PianoNotation 69/69、隔离 Host 4/4，144 次新格式绘制、38 组合 XSD、64 冻结指纹一致；第26批 491 个有效 SMuFL 命名变音符、1473 个 XSD 控制、526 组实际码点画面对照、15 组细笔画透明对照，MusicCore 34/34、PianoNotation 71/71、Core 518/518、隔离 Host 4/4、64 冻结指纹一致；第28批绝对／相对 tenths 定位、完整锚点及稳定纵向墨迹范围，288 个 XSD 控制、240 组原生定位画面、20 张像素边界核对，PianoNotation 74/74、Core 520/520、隔离 Host 6/6、64 冻结指纹一致；第29批共享音簇与文字共用实际墨迹，10 XSD 夹具、五类音簇×三视口×两主题×七控制共210次绘制，40 PNG 目视核对，PianoNotation 75/75、Core 521/521、隔离 Host 8/8、64 冻结指纹一致；第30批保留数字与CSS字号在默认适配后的相对比例，80 XSD格式控制、264次实际绘制、22 PNG，PianoNotation 76/76、Core 522/522、隔离 Host 7/7、64 冻结指纹一致，见 [验收](../p1-notehead-text/verification.md) | 全谱物理字号缩放、其余格式、更多复杂音簇组合、小字号专业可读性、并行资源整合验收 |

| 命名普通及辅助临时记号 | 第27批：491 个名称、三个书写位置、2946 个 XSD 控制、491 对原生画面和 42 组代表控制；MusicCore 35/35、MusicXML 45/45、PianoNotation 72/72、Core 519/519、隔离 Host 6/6，64 冻结指纹一致，见 [验收](../p1-notehead-text/verification.md) | 完整位置／格式与专业可读性、并行资源整合验收 |

| 点状记号独立颜色与透明度 | 第31批：八类符号、160 XSD 控制、978 次原生绘制、86 PNG、MusicCore36/36、MusicXML45/45、PianoNotation76/76、Core523/523、隔离Host8/8及冻结专项2/2，64 冻结指纹一致，见 [验收](../p1-notehead-text/verification.md) | 其余适用位置及书写样式、专业可读性、完整工作树集成 |
| 点状记号绝对／相对位置 | 第32批：九类符号、288 XSD 控制、432组1,728次原生绘制、144 PNG、36组精确像素位移；MusicCore36/36、MusicXML45/45、PianoNotation78/78、Core526/526、隔离Host12/12、64 冻结指纹一致，见 [验收](../p1-notehead-text/verification.md) | 其余适用书写样式、超界坐标、专业排版与完整工作树集成 |
| 点状记号独立书写字号 | 第33批：九类符号、1,584 XSD 控制、1,188次原生绘制、108 PNG；PianoNotation78/78、Core527/527、隔离Host14/14；64冻结指纹、432位置与264文字字号指纹一致，见 [验收](../p1-notehead-text/verification.md) | 字体族、字重、字形风格、物理缩放、极端字号及专业排版、完整工作树集成 |

| 合法缺省 note type | 第34批：保留源缺省类型、附点及精确整数duration/divisions；14时值、224组比例、反复、cue、4 XSD夹具；MusicCore37/37、MusicXML45/45、PianoNotation78/78、Core531/531、隔离Host8通过/1历史golden失败；18对像素等价、64冻结指纹一致，见 [验收](../p1-notehead-text/verification.md) | 无法精确确定的类型明确诊断及产品拒绝；小数duration/divisions、附点格式与打印控制、完整工作树集成 |

| 附点与加线打印控制（第35–36批） | 冻结 XSD 的 printout 与 note 文档确定：print-dot 和 print-leger 缺省为 yes；主体 print-object=no 时，未声明的两者才继承 no；print-leger 对休止符无效。`printout_reference.py` 生成音符／休止 × 主体、附点、加线各三种声明共54个合法完整4/4控制，Verovio 6.4.1 全部成功生成 SVG；沿可见性继承统计实际 ellipse/path，附点36/54、音符加线18/27与规范一致。独立引擎没有正确处理这些显式覆盖，不能作为此规则的正确性真值。第35–36批已验证可见主体及隐藏主体显式覆盖，58个合法 XSD 夹具，54组反复及混合声部控制；第36批 Core534/534、PianoNotation78/78、隔离Host10通过/1历史golden失败，48次新增原生绘制的像素差集无额外墨迹，64冻结指纹及第35批18组打印指纹不变。见 `printout-components-reference.json` 和 [验收](../p1-notehead-text/verification.md)。 | print-spacing 和附点独立位置/颜色/字号见第37批；print-lyric、其他字体样式、连线锚点组合及完整工作树集成另待核销。 |

| 逐附点书写样式与不可见占位（第37批） | 160份合法独立控制、118份合法原生控制；有序源属性、独立 placement/位置/颜色/字号、隐藏节奏占位，Core Red2项300问题→Green2/2；MusicCore38/38、MusicXML45/45、PianoNotation80/80、Core536/536、隔离Host12通过/1历史golden失败；48组336次附点绘制、12组36次占位绘制，48组精确14px位移及6×6→12×12像素字号变化，64冻结与30前序打印指纹一致。见 [验收](../p1-notehead-text/verification.md)、`dot-spacing-reference.json`。 | 附点其他字体样式、print-lyric及歌词占位、复杂符号组合、全谱物理缩放与完整工作树集成。 |

| 符干书写属性（第38批） | 冻结 XSD stem/position、172份独立Verovio控制（外部未消费48组独立样式）、192份反复显隐及280份原生XSD控制；源属性、独立颜色和端点、反转限制、反复及隐显通过。Core Red1项256问题→Green1/1；MusicCore38/38、MusicXML45/45、PianoNotation82/82、Core537/537、隔离Host11通过/1历史golden失败/2跳过，门禁补验2/2。216次实际绘制、154条前序指纹一致，见 [验收](../p1-notehead-text/verification.md)。 | 双符干、休止符短干、符杠独立颜色/ID、共享端点复杂碰撞、完整工作树及真机验收。 |

前述各批 T3 专项均保留五曲 40 指纹和萨蒂 24 发夹区间。上述证据仅核销已明确验证的属性组合，并不代表 7070 条索引全部通过。T1、T3 仍为进行中。

- 第39批：MusicXML 4.0 note/beam 的 color、optional-unique-id 在 partwise 控制中已贯通原始事实→投影→出现组／裁切→独立层级／钩实际墨迹；12份合法XSD控制，704包测试、93次新增原生绘制，ID不改变几何／演奏；颜色冲突取完整出现组首个有效声明、保留原始各成员事实。证据见 ../p1-notehead-text/verification.md 第三十九批；timewise／容器／异常输入组合待P1-T1阶段核销，不以本子集冒充全量矩阵。

- 第40批：显式双符干与休止短干，124独立XSD/Verovio、LilyPond实测对照、56合法原生控制；定向Red2项32断言→Green2/2，PianoNotation82/82、Core541/541、下层包同源复用83项、隔离Host16通过/1既存golden失败；168次原生绘制，12/12短干接触符杠、193前序指纹一致。复杂组合与完整工作树验收仍待。见 [验收](../p1-notehead-text/verification.md)。

- 第41批并行 T1 索引整理：复用已经实际通过的专项回执，将 partwise 音符的精确路径证据由18项增至117项；脚本校验路径存在、证据目录存在与无重复映射。7070条上下文及范围分类未变，每条仍为限定子集（未声明全部取值／组合或 timewise 等价通过）。

- 经核对原生 PointPosition/PointSize/PointColors 和 TextPosition/TextSize 的实际测试源，继续精确映射已验收属性，现为188个 partwise 限定子集；保留未验收组合状态。

- 第41批：音符级颜色继承，合法组件显式覆盖、全透明和无效值回落；96份XSD/Verovio对照、54份原生控制（46合法、8非法按预期拒绝），PianoNotation82/82、Core543/543、同源下层83项；隔离Host17通过/1既存golden失败，324次原生绘制，217前序指纹一致。源note/@color精确路径证据纳入索引，累计189个partwise限定子集；7070条上下文总数及未核销组合不变。见第四十一批验收。

- 第42批：普通变音符独立尺寸、字号、实际音头左边缘/谱表顶线位置与实际墨迹共享几何；88份合法XSD/Verovio对照、120原生控制（112合法、8非法按预期拒绝），PianoNotation83/83、Core545/545、同源下层83项，隔离Host18通过/1既存golden失败，720次原生绘制、253前序指纹一致。新增6个partwise路径的限定证据，累计195项；7070上下文索引不变。见第四十二批验收。

- 第43批：琶音源声明数组、同编号跨声部/谱表、方向、显隐、反复和实际墨迹。192份独立XSD/Verovio对照；36份原生控制及多声明夹具XSD合法；MusicCore38、MusicXML45、PianoNotation83、Core547全通过；宿主琶音24组216次实际绘制通过，301条前序指纹一致，历史视觉golden失败不变。新增8个partwise精确路径的限定证据，累计203项；7070上下文全集不变。default-x/y的原生专项、placement及冲突属性组合仍待核销。见第四十三批验收。

- 续接独立核查：对第十九批跨音连接线、第八类常用点装饰音及复合装饰音已有的实际端到端测试与原始回执补索引；新增39条已验证限定路径（不是新增实现或新测试），累计242，全集7070不变。包括四类滑奏/滑音线型、显式虚线间隔、84种波形字形、上下及显式纵向位置、颜色、vertical-turn/inverted-vertical-turn与复合波音/回旋音的明确修饰属性。仍不把未测属性、组合或timewise画面标记通过。

- 第44批：非琶音端点坐标、色彩与源ID共6个精确partwise路径补证，Core 549/549、PianoNotation 83/83、原生12组192次及旧括号6组探针均通过，前序425条指纹一致；累计248条限定证据，7070上下文不变。其余组合仍待核销。

- 第45批：延音线与圆滑线的 start/stop 书写样式及可见性，80份合法独立XSD/Verovio对照、84份原生控制（80合法、4故意非法），四包718项通过、隔离Host28通过/1既存golden失败，24组504次实际绘制，444条前序指纹一致。新增30条精确partwise限定路径（default-x/id以源与投影证据为限），累计278，7070上下文不变。continue/let-ring、源配对及其余组合仍待核销。见第四十五批验收。

- 第46批：曲线原谱配对、续接控制点和单音延音线；新增4条限定partwise路径，累计282/7070上下文。60份独立及22份原生XSD合法，727包级测试通过，12组132次原生绘制通过，468条前序指纹一致。Host29通过/1既存golden失败。跨系统与复杂反复仍待核销。

- 第47批：点方向独立源身份、书写偏移、原生力度/节拍/文字/导航/踏板符号。80份独立及69份原生XSD合法，732包级测试通过，196次原生绘制通过，Host30通过/1既存golden失败；422/480前序指纹一致，其他58条仅记谱投影和像素变化，演奏事实及发夹区间不变。新增58条精确partwise限定证据，累计340/7070。跨度方向及复杂组合待核销。

- 第48批续接：方向跨度三独立包184项、Core定向2项通过；完整Core与Host实际墨迹未验收，见../p1-notehead-text/verification.md。限定路径仍为340/7070，不提前核销。
- 下一结构批独立准备：barline_ending_reference.py及barline-ending-reference.json覆盖112份MusicXML 4.0 XSD合法、Verovio渲染成功的控制（11种小节线样式/3位置、反复翼、结尾号及文字/可见性、延长记号与导航等）；参考引擎存在middle位置与heavy-light样式不支持的警告，不能据此确定原生正确性。GrandStaffWrittenBarlineEndingRed.swift.draft补充中间小节线和真实内部右边界、结尾显示/演奏独立断言，尚未执行Red。
- 隔离候选.build/piano-notation-engine/p1-barline-source：基于既有包源码建立共享MusicXMLWrittenElement及MusicXMLWrittenBarline源身份/出现身份模型，小节线保留有序子元素、属性、文字及实际tick；反复/结尾演奏指令由同一声明派生，右小节线取最长声部结束位置。针对反复后D.C.二次展开按实际出现身份查找，防止书写小节线与方向重复。MusicXMLWrittenBarlineTests含八种导入组合、结尾隐显及反复后导航三个测试入口；7份XML控制已通过冻结XSD（barline-source-native-xsd.json）。首次校验遗漏本地catalog致schema无法编译，恢复XML_CATALOG_FILES后通过。两次隔离visionOS 27.2 build-for-testing实际退出0，最终arm64构建见BarlineSource-build-recheck.{exit,log,xcresult}；14份变更及完整基线/最终哈希见changed-files.txt、base-source-sha256.txt、final-source-sha256.txt。未执行运行测试，未移入工作树、未提交。第48批通过后先核对现有代码漂移，再迁移唯一外部MusicXMLWrittenDirection.Element消费者至MusicXMLWrittenElement，实际Red/Green及完整回归后接入记谱投影/布局/墨迹；不能把隔离构建冒充交付。

- 发夹既有实测证据补索引：新增14个partwise精确限定路径与14个timewise仅源声明/展开证据路径；累计354个partwise、14个timewise限定子集，7070上下文总数和分类不变。未将timewise源验证视为原生绘制。 证据见 expand_schema.py、schema-contextual-uses.json、../p1-wedge/verification.md；其余组合不自动核销。

- 第48批 42308f6a：方向跨度原生验收完成。四包748项（MusicCore46、MusicXML47、PianoNotation91、Core564）全部通过；隔离visionOS 27.2 Host30通过/1历史golden失败/1萨蒂开关遗漏跳过，独立补验萨蒂1/1通过。134新增原生墨迹（108踏板/方向线、6八度线、20括号），676前序实际指纹逐字一致；演奏事实、五曲基线及24萨蒂区间一致。金样实际哈希ebe30cf43e97a39bed994fd9bb7a39db4bd09f31bada36148c537629900e66b1不变，历史失败未修改。17源码哈希一致。证据 research/p1-notehead-text/verification.md。P1-T4继续小节线/结尾及其他结构。

- 第48批证据索引：补录踏板编号、八度线、dashes与bracket已实际验证的20条partwise限定路径，累计374个partwise、14个timewise源限定路径；7070上下文总数与分类不变，其他属性组合未核销。
- 第49批书写事实 42fef9b2：隔离 MusicXML 50/50（BarlineSource-run-summary.json），14候选文件哈希复核后迁入，唯一外部元素类型消费者同步更新；主工作树 Core 定向2/2（BarlineSource-Core-integration-summary.json）。反复、结尾与导航书写源事实及实际访问身份通过。原生样式/隐显实际Red2项5断言失败（Barline-Core-red-summary.json）；下一层实施与验收单独进行。
- 第49批渲染候选：11种小节线样式、3位置、独立颜色与透明度、合并反复边界、隐式边界与显式none的区分；真实书写结尾文本及print-object独立于演奏。Core Red2项5断言失败→Green3/3，完整Core624/624、MusicCore47/47、MusicXML50/50、PianoNotation93/93，合计814/814（BarlineStyles-*-summary.json）。首轮PianoNotation旧手工夹具未迁移，补齐后全量通过。57份新增原生XSD合法（33 Host、24 Core）。隔离Host 29文件哈希一致，首次构建命令超时，恢复使用原派生数据，尚未取得墨迹回执。结尾跨度完整配对/跨视口、winged、barline内延长记号/导航与样式后续继续核销；4份跨视口ending原谱XSD已通过，Red草稿GrandStaffWrittenEndingSpanRed.swift.draft未激活。

- 第49批渲染 dd0004a9：814/814包级通过；visionOS 27.2 Host32通过/1历史golden失败/0跳过。198组小节线实际墨迹全部通过；810前序记录全部重跑，12逐字一致、798变化，五曲十组演奏事实不变、仅萨蒂两组notation变化。常规小节线从固定1.2pt改为0.16谱间距单位，真实裁切坐标及边界留距也统一；历史金样actual更新至63595893ec6e60d50a30c01f6379c3df65d983b45380ac5ed244fb749306172d、sampledInk仍975，expected未改。见BarlineStyles-App-summary.json、BarlineStyles-prior-fingerprints.json、BarlineStyles-native-ink.txt、BarlineStyles-final-source-sha256.txt。新增12条限定partwise证据，累计386个partwise、14个timewise源限定路径，7070总上下文不变。完整结构族未关闭。

- 第50批 9ed97bb9：原谱结尾按编号（含逗号列表与未知号）/part及访问配对，删除视口内临时配对；独立文字、书写位置、颜色及端点折线，完整区间裁切和系统关系。Core真实Red1项14断言失败→定向3/3；完整Core625/625、MusicCore最终50/50、PianoNotation95/95，共770项；扩大原生Canvas测试144组合全通过（3宽度、2主题、2端类型、3时点、起止各自显隐），8份XSD合法。首轮CGPath非Sendable编译失败，复用SDK SwiftUI Path后通过；独立MusicCore旧构建早于源码，已按最终源重新构建复验。9个新增partwise限定路径，累计395，14个timewise源限定路径不变。完整App Host仍属P1阶段门禁；font-family/size/weight/style组合、系统归属实际像素及其他结构仍待核销。证据 research/p1-reference/EndingSpan-*。下一批repeat winged及barline附属记号，Verovio五个winged参考实际相同，W3C原始5示意图已核对。

- 第51批 a89d353b：五种winged取值及缺省、镜像与单/双翼分别锚定真实粗细笔画，合并/分谱表及隐线几何验证；SMuFL专用repeatDot U+E044与本地Bravura实际测量0.4×0.4 staff spaces。Verovio五种参考同形，不冒充几何真值；冻结W3C五示意图。Core Red1项12断言失败→Green1/1；完整Core626/626、MusicCore50/50、PianoNotation96/96，共772项，72次原生Canvas、12组五种墨迹区别，缺省等于none，单双翼红色像素量实增；6份XSD合法，重复展开音符/小节/指令不变。证据 research/p1-reference/RepeatWing-*；新增1条精确限定路径，累计396。完整Host仍属P1门禁。下一批小节线附属记号原生Red已建立，尚未执行。

- 第52批 c9e3fb6e：统一 ScoreWrittenPointMark / GrandStaffPointInk，移除仅 direction 命名的旧模型；barline 附属 Segno、Coda、双侧 fermata 保留实际小节 occurrence、声明 ordinal 和自身横向锚点。Red 1 test / 64 failed assertions；Green 1；最终 MusicCore 50、PianoNotation 97、Core 627，共774项通过，零失败/跳过；30组带色/省略原生画面对照、16种 fermata 形状/方向测量墨迹、边界锚点和2份 XSD 校验通过。重复结构的音符/小节/播放指令不变；barline segno/coda 播放目标、fine、wavy-line 等尚待独立核销。App Host 已更新类型引用但本批未重跑，阶段门禁待执行。证据 research/p1-reference/BarlineSymbol-*。

- 第53批 bba4157e：小节线 wavy-line continue 关联唯一原谱波形线，并随真实反复访问分段；原谱/演奏身份、颜色与 SMuFL 波形、35 tenths 垂直锚点、遗漏/歧义诊断均验证。Red 28 项断言失败；初次 Green 仅测试误认重复次数为小节 occurrenceIndex（已改核对实际展开身份）；最终 MusicCore 51/51、PianoNotation 97/97、Core 628/628，合计 776/776，零失败零跳过；12 组 visionOS 27.2 原生墨迹、2 份 XSD 合法控制。源及演奏 note/tempo/controller 和 measure 序列不变。证据 BarlineWavyLine-*-summary.json、BarlineWavyLine-native-ink.txt、BarlineWavyLine-native-xsd.json、BarlineWavyLine-final-source-sha256.txt；仅记谱 Host 测试引用迁移，阶段 Host 门禁仍未运行。新增 6 条限定验证上下文，partwise 累计 415，timewise 14；其余 wavy-line 属性及播放跳转规则未宣称完成。

- 第54批 205b930b：统一原谱反复和 D.C./D.S./To Coda/Fine 边界遍历，保留命名小节线目标、after-jump、time-only、隐含 forward-repeat，独立 sound 不伪造可见方向。实际 Red 6/56 tests 19 断言失败（首轮选择器空跑不作为证据）；最终 MusicXML 57/57、Core 628/628，零失败零跳过；16 份 XSD 合法。10 份源码/测试哈希与提交一致。内部跳转与数值 Fine 保留明确未支持诊断，Host 门禁待验。证据 NavigationBoundary-*；新增3条 partwise 小节线限定路径，累计418，timewise 14。

- 第55批 f87303ec：反复与非连续导航恢复目标原谱已声明的有效调号、拍号、谱号与移调；按 part/staff 保留同拍显式声明，清除已失效的局部覆盖，不重复生成不变状态。Red 37断言失败；最终 MusicXML 59/59、Core 629/629，零失败/跳过；7份XSD与6组原生Canvas（3宽度、2主题，独立显式对照相同、缺失对照不同）通过。证据 AttributeTraversal-*，docs/data-flow.md 同步。未声明属性的清除、拍号字形与复杂组分尚待独立核销；本批仅验证状态恢复，不增加独立记谱格式覆盖路径。

- 第56批 0769681d：结构化拍号贯通 ScoreMeter→AttributeChange→固定谱首/谱中统一墨迹，六种 symbol、加法/复合分组、分谱表生效与恢复、11 种音符式分母；取消旧字符串渲染与固定拍号宽度。Red 36+24 失败断言；最终 MusicCore 51/51、MusicXML 59/59、PianoNotation 99/99、Core 631/631，零失败/跳过；14 份 XSD、36 组 3 宽度/2 主题原生对照；Verovio 6.4.1 对照证据（note/dotted-note 外部转换退回数字，不作为正确性基准）。旧几何快照仅 94 行 x 坐标变化，最大归一位移 0.002，其他几何与事实未变；完整重验通过。已覆盖 423 个 partwise 限定上下文，14 个 timewise 源声明上下文；senza-misura 原始文字/空值、print-object、separator、interchangeable、样式位置仍待核销。宿主测试仅迁移接口，未执行 P1 全阶段门禁。证据 WrittenMeter-*。

- 第57批 e251f319：拍号隐藏仍保留主节奏且不绘制、不增属性空列；senza-misura 空内容无墨迹，X/libero 原谱符号文字保留；五类 separator，六类 time-relation，交替拍号独立组分/符号/分隔符且不增加主拍数，反复恢复原声明，缺失 relation 采用括号布局约定。Red 48 断言失败→Green；MusicCore 51/51、MusicXML 60/60、PianoNotation 100/100、Core 632/632（合计843，零失败/跳过）。18 份 XSD、6 组宽度/主题原生像素对照（每组16变体的固定谱首和谱中）；Verovio 6.4.1 全部读取但部分分隔符、无拍号文字/关系符号省略，不当作正确性基准。准备阶段一次测量可见属性和间距，滚动不重复测量可见性。累计432 partwise 限定上下文、14 timewise 源声明；拍号字体、颜色、位置、id及复杂组合仍待核销，P1 阶段宿主门禁未执行。证据 MeterAppearance-*。

- 第58批 5ed6ed4b：保留拍号原始属性及 ID，含定位/对齐；RGB/ARGB 颜色、字号整体缩放、无拍号文字与关系分隔符字体族/字重/字形样式接入原生墨迹，音乐符号仍使用规范 Bravura。Red 60断言失败→Green；首轮 Green 构建因共享解析 helper 私有访问失败，收敛为同一内部 helper 后通过。最终 MusicCore 51/51、MusicXML 61/61、PianoNotation 101/101、Core 633/633（合计846，零失败/跳过）；11份XSD、6组宽度/主题 × 固定谱首/谱中样式对照，每组10变体；Verovio 6.4.1 11/11 可读取但样式不完整。14个字号合法/非法比例对照、原始13项属性/ID分谱表反复恢复通过。累计438 partwise 限定上下文、14 timewise 源声明；位置及对齐仍须实际核销，音乐符号替代字体未实现，P1 Host 阶段门禁未执行。证据 MeterStyle-*。

- 第59批 1056d06d：拍号全局 tenths 定位与对齐、实测墨迹统一间距/谱表高度/视口裁切，固定谱首横向以拍号槽重新定基，谱中以属性列为原点；文字 baseline 为实测基线，音乐符号为谱表中心约定。Red 12失败断言→Green 1/1；PianoNotation 102/102、Core 635/635，零失败/跳过；MusicCore、MusicXML 源码不变且沿用第58批51/51、61/61。12份XSD、6组3宽度/2主题谱首谱中像素对照、4个双谱表左右边缘位移保留墨迹案例通过。累计444 partwise 限定上下文、14 timewise 源声明；专业视觉审查、音乐符号替代字体及P1 Host阶段门禁仍待核销。证据 MeterPosition-*。

- 第60批 b4d8a8f6：固定谱首传统调号改为逐谱表读取有效事实，移除全局调号和重复文本字段；共享/独立/显式零及共享恢复正确，拍号槽由较宽调号决定。Red 7处断言失败→Green；PianoNotation 103/103、Core 636/636，零失败/跳过；沿用第58批未修改的 MusicCore 51、MusicXML 61。5份 XSD、6组宽度/主题各5种原生画面对照通过。旧模拟器被移除（目标不可用）；重建隔离 visionOS 27.2 设备 DC05AED0-7425-4963-AECF-B8B0FE895923，排除0测试的错误选择器回执。累计447 partwise 限定上下文、14 timewise 源声明；独立 part 角色、显式取消、非传统调号、源样式及宿主阶段门禁仍待核销。证据 KeyStaffScope-*。

- 第61批 2bee2392：调号持续状态与一次性取消声明分离，保留源属性；隐藏谱首及谱中调号不生成墨迹或空列而保留临时记号状态；显式取消 left/right/before-barline 与无小节线回退，跳转恢复不重放历史取消。Red 18断言失败→Green 2/2；MusicCore 51/51、MusicXML 62/62、PianoNotation 104/104、Core 638/638（855项零失败/跳过）；10份XSD、Verovio 10/10读取、6组宽度/主题各2类原生墨迹对照。源哈希与验收一致。累计450 partwise限定上下文、14 timewise源声明；独立part角色、选择性取消还原（22组参考证据 KeySelectiveCancellation-reference.json）、非传统调号、八度与源样式、专业视觉及宿主门禁仍待核销。证据 KeyDeclaration-*。

- 第62批 b99f6443：显式取消选择性还原旧调号中失效的升降号，未声明取消仅归零自动还原；谱首/谱中统一字形序列及占位（含组间距）。Red 644处失败断言→15×15×4=900组合通过，PianoNotation 105/105、Core 638/638；沿用未修改的 MusicCore 51、MusicXML 62（856项零失败/跳过），22份XSD和Verovio、6组原生隐式/显式零墨迹等价。源哈希一致。累计450 partwise限定上下文、14 timewise源声明。下一批调号实际谱号定位：KeyClefPlacement-reference.json 的30份XSD/Verovio，LilyPond 30份中20份忠实转换，16一致/4存在位置差异、10退回 treble 不作证据；G2/F4/C3/C4八组一致，现有传统调号部分八度位置错误，需修正。独立part角色、非传统调号、显式八度及样式、宿主门禁待核销。证据 KeySelectiveCancellation-*。

- 第63批 4b45b52c：调号、音符共享实际谱号的书写音级坐标，小节线前还原使用此前谱号，原生 SMuFL 基线对齐。Red 9断言失败→Green，225组谱号/调号条件，MusicCore51/51、MusicXML62/62、PianoNotation107/107、Core639/639（859项零失败/跳过）。30份XSD/Verovio，坐标25/30一致；LilyPond忠实转换20份中17份一致，罕见谱号采用同底线音级紧凑排布，剩余差异已记录。源哈希一致；累计450 partwise限定上下文、14 timewise源声明未扩大。显式八度、非传统调号、源样式、独立part角色及P1宿主门禁仍待核销。证据 KeyClefPlacement-*。

- 第64批 039ff2d2：传统调号按原始序号保留显式八度与一次性取消八度，取消覆盖/继承及反复恢复分离；实际谱号坐标、位移墨迹范围纳入测量，演奏事件不变。Red 17断言失败→Green；2100组谱号/序号/八度，42份XSD，12组原生墨迹对照；MusicCore51/51、MusicXML63/63、PianoNotation110/110、Core640/640（864项零失败/跳过）。11份源码哈希一致。累计453 partwise限定上下文、14 timewise源声明。Verovio部分显式八度未忠实显示，第二参考引擎运行未取得回执；极端跨谱表位置的专业避让待P2，非传统调号、样式、独立part角色及宿主门禁待核销。证据 KeyOctave-*。

- 第65批 3b6418b7：传统与非传统（含空）调号独立建模，按源顺序保留数值变音、41种MusicXML变音声明、指定SMuFL、八度；固定谱首与谱中共享字形布局，实测混合记号宽度；分谱表反复恢复、谱中临时记号重置及演奏事件不变。Red 10断言→定向3/3；MusicCore52/52、MusicXML64/64、PianoNotation111/111、Core643/643（870项零失败/跳过）。17份源哈希一致；46份XSD/Verovio参考（14个非空谱例缺参考墨迹）、5份新增XSD及12组原生墨迹。首轮Green表达式类型检查超时、独立记谱测试宏rethrows编译失败，等价改写后全绿。新增4条限定路径，累计457 partwise、14 timewise；调号样式、独立part角色、完整宿主阶段门禁未核销。证据 KeyNonTraditional-*。

- 第66批 ef45aa5f：传统和混合调号共享字号、RGB/ARGB（含透明）、书写坐标；组内相对音级不变，当前声明样式控制取消记号，独立小节线前锚点保留。固定谱首调号槽与谱中属性列分别定基，垂直以顶线/首个可见基线定位。Red 120断言→Green，12组原生绘制对照、22份XSD、42份独立参考；Verovio除隐藏外的样式几何相同，不作为正确性基准。PianoNotation113/113、Core644/644，未修改MusicCore52/MusicXML64且源哈希复核，合计873零失败/跳过；7文件哈希一致。累计463 partwise、14 timewise限定上下文。音乐字形仍使用统一Bravura，替代字体族/字重/字形风格、独立part角色及完整P1宿主门禁待核销。证据 KeyStyle-*。

- 第67批 bd7d558f：所选逻辑乐器的谱表角色绑定原始Part/staff；固定谱首、练习、欣赏及静态谱页共用原始作用域，双Part反复恢复各自调号、拍号和谱号，不改演奏事件查询。Red 126断言→Green 4/4；4份XSD，144组原生墨迹控制，完整套件重放哈希一致；MusicCore52/52、MusicXML64/64、PianoNotation114/114、Core646/646，合计876零失败/跳过；锁定依赖Host构建成功，真实Host5/5（含原生谱页、分Part导入、滑音视觉）。旧视觉测试编译修复独立提交2b2441f8；依赖门禁及9份源哈希复核通过。累计463 partwise限定上下文、14 timewise源声明（本批不增加独立路径）。完整P1宿主门禁、谱号移八度及样式仍待核销。证据KeyPartRole-*。

- 第68批 08911413：G/F/C移八度谱号统一书写音级（每八度7级）、显式调号八度、标准SMuFL及补充数字、实际字体轮廓宽高与基线；演奏音高不变。Red 120断言→Green 15/15；45份XSD、15份Verovio独立参考、57组字形、30组谱首墨迹、15组实际列间距；旧0.7谱号槽侵入15/15实际墨迹，几何基准仅更新25/108行横向锚点，其他字段不变；Core首次完整646过1失败，独立间距证明后最终648/648；PianoNotation115/115；锁定依赖visionOS27.2 Host5/5；依赖门禁、13文件源哈希一致。MusicCore52与MusicXML64未修改，沿用67批回执。新增1条partwise限定上下文，累计464 partwise、14 timewise（仍非全量）；超出±9八度、谱号非标准线及隐藏/附加/样式/小节线前后、P1全阶段门禁未核销。证据 ClefOctave-*。

- 第69批 5cd7c716：共享ScoreClef、隐藏及none谱号持续书写状态，缺省number=1；Red 10断言失败→Green 11参数组，9组原生墨迹，31份XSD（17参考、14原生）。MusicCore53/53、MusicXML65/65、PianoNotation115/115、Core650/650（649全量+1旧夹具完整属性复验），883项；Host6/7（5既有+Rain导入通过，额外曲库指纹差异待单独复验），依赖门禁及15文件源哈希一致。13份历史标记探针精确重建旧指纹，9份新指纹与实际Host完全一致，其他快照、行数及所有非mark行不变；仅9项notation基准改动，宿主复验命令c098834d-58b9-4c3f-9b31-fe276d05f90d。证据ClefVisibility-*。新增6条partwise限定路径（ID/颜色/相对位置仅源证据）、8条timewise仅源和展开证据；累计470 partwise、22 timewise，7070上下文不变。附加谱号、可见样式、after-barline、非标准线及超域八度与P1门禁仍待核销。

- 第70批 3e184980：附加谱号与持续主谱号分离，局部有序声明不继承或合并，反复按访问复制；G/F/C附加谱号忽略line，四尺寸共享字体实际墨迹与列间距，隐藏无墨迹。Red 2测试/12组共104断言失败→Green 2/2，新增原生Canvas 1/1、48组四对照；46份XSD有效。MusicCore54/54、MusicXML66/66、PianoNotation116/116、Core653/653（889零失败/跳过）；旧独立视觉夹具迁移至测量Placement后全绿，未改断言。锁定依赖visionOS27.2 Host6/6含专业曲库，18份源哈希一致、48组完整重放哈希一致，依赖门禁通过。新增3条partwise限定路径、2条timewise仅源及展开路径（累计473/24，7070上下文不变）。可见样式、after-barline、主谱号非标准线、超域八度、完整P1门禁待核销。证据ClefAdditional-*。

- 第71批 e159391d：固定谱首与谱中直接使用ScoreClef及同一实测Placement，统一字号、RGB/ARGB、透明度和墨迹边界。Red 1测试/4参数组144处失败→Green；24组原生绘制条件完整重放通过，24份XSD有效；PianoNotation117/117、Core654/654、visionOS27.2 Host6/6均零失败零跳过，11份源码哈希一致，依赖门禁通过。MusicCore54/54、MusicXML66/66沿用第70批不受影响证据。更新color限定证据并新增font-size partwise限定路径；累计474 partwise、24 timewise，7070上下文不变。谱号位置、after-barline、非标准主谱线、超域八度等仍待所属完整语义族核销。证据ClefStyle-*。

- 第72批 0352eb91：谱号默认/显式小节线前后、绝对与相对位置及补充八度数字字体；固定谱首和谱中统一实测字形几何，调号/拍号占位及正文像素裁剪共用布局边界。Red：Core 4断言、PianoNotation 2测试/8参数失败。PianoNotation120/120（659参数运行）；Core完整回归653/656，三个失败项修正测试夹具、抗锯齿墨迹量与确证横向基准后定向3/3，生产源码未再修改；MusicCore54与MusicXML66沿用不变证据；visionOS27.2 Host6/6，依赖门禁通过。12份XSD、24组双文档格式×双谱表×反复×显隐/前后×主题的综合原生谱首及谱中哈希对照，72组翼符覆盖量，12份源及测试文档哈希一致。累计487 partwise、69 timewise限定路径；timewise为指定组合的源/投影与整组墨迹一致，不等于每属性独立外观覆盖。非标准谱线、超域八度、替代音乐字体、measure-style/directive及完整P1门禁仍待核销。证据AttributeFamily-*。

- 第73批 117db4d2：四类小节缩写共用源声明、区间映射及原生测量墨迹。MusicXML Red66/67→67/67，Core 原生 Red100断言→首次36失败（小节与音符访问编号不同）→6/6 定向；最终 Core664/664，MusicCore54/54、MusicXML67/67、PianoNotation120/120、Host6/6，共911零失败零跳过。76份扩展XSD、21份参考（含尚未交付directive）、40组明暗/谱表/宽度原生对照、重复访问/声部排除/分页/14时值与字号/异常控制；29份源码哈希一致，依赖通过。新增24 partwise、20 timewise限定证据，累计511/89；字体替代、复杂组合及未通过原生断言的timewise条件仍待核销。证据 MeasureStyle-*。

- 第74批 643e4ee3：谱表定义/连接符源、有效状态、原生绘制；42组两格式及双主题对照、10组反复访问、18组全局位置（28pt/14pt）、54份扩展及26份参考XSD。Red82；扩展两处浮点误差修正；坐标Red24→首Green4（整体画布平移的断言）→Green0。MusicCore54/MusicXML68/PianoNotation121/Core667=910，基于117db4d2已验收App快照+相同40文件的Host6/6，依赖通过。实时工作树R1 NativeMotionGeneration类型推断失败另保留为整仓集成缺口。新增限定路径，累计535 partwise/113 timewise；源保留、部分组合证据与逐属性实际位置不可混称全部完成。单独谱表数变化、独立连接符端点、字体替代、组合及极端条件仍需核销。

第75批（44b12c62）：原谱defaults/print/系统分页布局，54组原生比较、58份XSD，独立包914项通过证据（字形目录唯一新增项单独复验）、隔离Host6项，24份候选哈希一致。限定证据603 partwise/181 timewise。

第76批（dd681267）：原始score-part名称/缩写声明与局部print独立继承、首/后续系统与上下谱表作用域。PartLabels-Core-red-summary实际16组34失败；Green78组（22新+56回归）；26份XSD、13份partwise Verovio参考（部分显隐及局部覆盖有差异，未当成原生一致证明）。四包917/917、隔离Host6/6、依赖通过，8份候选哈希一致。账本622 partwise/200 timewise，仍为限定子集；剩余样式组合及全谱appearance/字体默认值未核销。隔离Host沿用117db4d2 App基线并同步602份当前包源码，不代表并行R1整仓通过。

第77批（80ce3cb7）：最终四独立包925/925（MusicCore55、MusicXML69、PianoNotation126、Core675），隔离Host6/6，全部实际exit0、零失败零跳过。两轮Red合计180失败断言，最终68组参数化专项通过（54默认值+12移八度+2谱号组各11例）；54初始+48扩展XSD及2初始控制有效，28+24 partwise Verovio读取，替代字形未被参考引擎消费，不能当成正确性真值。39个候选SHA与606个冻结输入一致，依赖门禁10包31目标通过。账本新增28限定路径，636 partwise/214 timewise，7070总数不变。保持P1-T4 in_progress；任意music-font、全部书写文字角色继承/组合、物理字号及歌词专用默认值仍待核销；隔离宿主并非R1整仓。下一步按现有字体/书写布局语义族集中补齐未覆盖项，不重新运行已通过的Red或重复旧实现。 证据 EngravingDefaults-*。
