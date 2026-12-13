# P2 · 分离音乐基础、演奏事实与专业演奏引擎

阶段结果：静态记谱、曲谱读写、实际演奏事实、指法及物理求解能够分别使用；欣赏和离线生成直接消费专业能力，不再依赖旧 Practice 模块。

## 方案与依据

按 [长期目标](../../../docs/architecture.md#target-package-boundaries) 实现四个独立音乐基础包。保全 MusicXML 自有的类型化格式文档与既有格式能力、MusicCore 的格式中立事实、PianoNotation 的几何与绘制；原始来源与中立模型分别表达不同事实，不复制同一规则。
新增独立 `Packages/PianoPerformance`，在同一 SwiftPM 包内先采用两个单向 target：`ScorePerformance` 持有唯一计划、已选规划事实、机械时序及格式无关的演奏事件调度；`PianoPerformance` 消费这些值及实际几何，持有离散与连续规划、运动学和接触约束。`CPianoContactQP` 随唯一求解消费者迁入该包，不被纯事实 target 或产品直接导入。两 target 可独立被消费者导入；不为概念层级额外创建多个 SPM。
在 HappyPianistCore 内设置 `ScorePreparation` target，调用独立格式包读取类型化事实，进行模型映射、钢琴选谱、书写投影及必要的中立演奏准备。Library 直接使用最小格式校验入口，只在真实业务需要时消费 ScorePreparation；Shared/Recital 与 PerformanceExport 在实际装配点直接消费准备结果、演奏事实与独立引擎，不能通过 Practice 取共用能力。ScorePreparation 的静态/共同准备不得依赖 PianoPerformance 或 CPianoContactQP；需要求解的消费者按需组合，不能通过运行时不调用来掩盖传递链接。实际文件名与必要访问级别按 P1 的调用者核查，不公开内部实现、不保留转发模块或 @_exported。

<a id="p2-t1"></a>
### P2-T1 · 交付完整独立的类型化 MusicXML SDK

P1 冻结版本的 `Packages/MusicXML/Package.swift` 的正式与测试 target 依赖 MusicCore；`MusicXMLModels.swift`、`MusicXMLParserDelegate*`、`MusicXMLWritten*`、`MusicXMLStructureExpander` 等公共模型、解析器及结构操作直接使用共同类型。以实际源码、格式规范、既有独立能力和真实消费者重新确定切割边界；历史审计仅作追溯资料，本任务是唯一实施 owner。完整指既有已支持子集，不扩展全部标准或新增 writer，不重开 P0/P1 或改写历史 Go。

按[长期职责契约](../../../docs/architecture.md#target-package-boundaries)先区分格式解析、格式语义、中立规则与产品策略；解除依赖不能以职责迁出为代价；现行契约覆盖旧切割记录中将 SDK 降为 raw tree/token/event、把格式语义交给产品的执行解释。对 P1 冻结的公共 API、已支持语义及测试断言逐项确认新的所有者，再实施切割：

- MusicXML：XML/MXL 容器、源树与身份、类型化文档及分谱/小节/音符/休止/属性/方向/记号模型；按 MusicXML 规范解释元素与属性、缺省值、声明作用域、editorial、书写节奏、反复/导航声明及必要格式结构处理和验证。保留既有可访问的原始值、精度、未知 token 与必要文档顺序，不借本轮重构扩展全规范或构建完整通用 DOM。外部使用者无需自己遍历 XML 元素或重建这些已有格式语义。原始树、索引和事件流可以保真或作为内部实现，但不能替代类型化接口。仅依赖 MusicXML 格式规范即可确定的事实、规则和错误均归此包；合法非钢琴文档不受 HappyPianist 产品限制。源端点关联、属性恢复、分谱筛选与结构所需输入由 SDK 一处建立，直接提供类型化结果、访问身份及诊断。
- MusicCore：保留 `ScoreWrittenPitch`、`ScoreWrittenRhythm`、`ScoreTimebase`、SMuFL、音乐身份、已关联跨度及真正中立的 occurrence/音乐规则。`ScoreWrittenRhythm.resolvedNoteType` 的 UInt128 精确显示推断继续唯一留在 Core；SDK 提供显式/省略/非法声明状态、原 duration/divisions、dots、time-modification 及既有格式验证，映射后再验证原显示推断与产品 missingType。源 number/type/default/scope 与 forced matching 属格式规则，不能移入中立包或为 SDK 独立复制 Core 算法。
- ScorePreparation（P2-T4 前可沿用既有适配位置）：消费已解析的类型化 MusicXML 模型，映射到中立书写/演奏事实并应用产品选谱和演奏策略；不得通过逐标签事件、字符串属性解析或原样迁入 ParserDelegate 重新实现格式解析。区分规范本身的重复/跳转与具体演奏选择，原谱声明、实际 occurrence 和应用策略不得混为一份事实。

结构处理保留完整展开、仅 repeat/ending、仅 sound jumps 三种既有模式，消费传入的当前 typed/visit 值、选部结果和当前有效/剩余结构指令。成功按旧口径消费或保留指令；失败、无计划及限制触发原样返回整个当前输入。二次/分阶段展开按当前输入和剩余指令产生新访问，不能回到不可变 source 重放已消费指令；筛选只过滤当前结果，不重建 written order 或重置保留项的 occurrence、时间和 repeat pass。

逐项审查 `MusicXMLModels`、`MusicXMLParserDelegate*`、`MusicXMLWritten*`、editorial、属性遍历、谱表时间线、结构展开和相关测试：按字段、函数与规则划界，优先直接改造现有解析器及必要类型，不另建完整 DOM、事件回放器、第二语义解析器或全量镜像模型。确有保真需要的原始信息留在格式模型；中立模型只映射消费者所需的音乐事实。`MusicCore/ScoreWrittenOrnament.swift`、`ScoreArticulationAppearance`、`ScoreFermataAppearance`、`ScoreNoteLinePairing`、`ScoreEndingPairing` 等也须逐项分辨格式 token 解释和中立语义；格式专属判断在格式边界完成，共用记谱规则、SMuFL 与来源证据不机械迁移或删减。现存 `WrittenMeasureStyle/StaffLayout/PrintLayout/PointDirection/DirectionLine/BarlineProjection`、`ScoreNotationProjection` 源 beam 分组和 `ScoreTimingScheduleBuilder.applySlurs` 中的格式解释也须归位，不能仅按先前迁出的 25 文件定范围。

- 消除两次读取/解析：`PracticePreparationService.prepare` 先直接 `Data(contentsOf:)` 再经 `MusicXMLParser.parse(fileURL:)` 读取 MXL；普通 XML 的 Data 入口又绕开文件 URL 的大小校验。统一经 MusicXML 的合法输入读取、容器解包与类型化解析入口，以同一次受限读取的原始文件字节计算 revision/SHA（MXL 是原容器字节，不是解包后 XML），所有后续语义消费同一输入身份；不为 SHA 另读源文件。独立 Data 入口先检查 Task 取消，再验证原始 Data 的适用限额；旧直接 Data 调用超过原始大小限额仍成功的行为改为 `sourceFileTooLarge`，作为本任务已设计的独立安全边界变化核销，不并入下述 7/25 条 Export 预期或 43 条 oracle 的 duration 许可。
- Export 保持现有 profile/options 判定及 nil、generic、R1、`requireMechanicalSourceSupport` 条件；invalid profile 仍先于读取、取消与格式诊断。SDK 同次受限读取并完成全部 typed parse 后，在任何选部或展开之前，由产品检查全源所有 SDK 已识别音符的 tie/tied `time-only` 声明存在性；空字符串、空白或无效值均为 present，不能被值解析失败抹成 absent，也不能限于可播放、已映射音高或选后 notes。default-namespace 自定义 URI 和 timewise 直属 note/tied 已被旧 SDK 识别，仍受此资格限制；不得另按 URI、XSD 父级或严格层级筛掉它们。未识别为音符声明的同名 unknown 不充当产品资格；保留既有 prefix/timewise 支持范围，不借此扩大 XSD 或全部 namespace 支持。
- 同任务删除 `Tools/PerformanceExport/SourceCandidate.validateSourceTimingSupport` 的 `UnsupportedTieGuard` 与第二 XMLParser，并由真实 prepare 的已解析入口复用同一完整 typed 结果及原输入字节；不增 partial document、early-stop、replay 或兼容路径。格式失败沿 SDK 与现有 Preparation 错误 owner。文件入口先检查常规文件身份与原始大小并成功打开文件，随后在受限读取前及过程中检查 Task 取消，发生在归档解析之前；因此已取消的常规损坏 MXL 可先抛 `CancellationError`，不为重现旧归档错误继续读取。该 SDK 直接入口变化独立记录新旧回执；已进入 XML 解析后的取消/语法、首个 rhythm、最后 metadata 口径保持，产品资格仅检查成功解析的完整文档。`PracticePreparationService.validateWrittenRhythm` 与 `MusicXMLParserDelegate+Notes` 的重复条件按事实所有者收敛：格式合法性在解析端判定一次，产品无法解释的独立语义约束留实际消费者。导入前检查和真正读取/解包时的检查不是同一信任边界，保留文件、压缩、路径和用户数据保护，不重复校验已验证且未改变的同一值。
- 旧 `HappyPianistAVPTests/Support/KnownDeviationManifestTests.swift` 与 `PianoPerformanceKnownDeviations.json` 仅维护历史 planned/路径存在性，54 条记录中有 40 次失效路径引用（30 个不同路径）。本任务立即移除这一失效专用清单和测试入口，保留原始历史以及所有仍适用的真实行为测试；不重新搭建覆盖状态表，不删除 `PianoPerformanceFixtureManifest` 等仍有实际消费者的夹具。

同任务逐字段清理 Core/记谱的 XML 与产品泄漏：`ScoreAttributeTimeline` 的 number/default/scope 和单 part 双谱默认、`ScoreMeter` 的 token 判读、`ScoreNotationProjection.init` 隐式源配对、`ScoreStaffLayout` grandStaff fallback，以及 PianoNotation 的 tuplet、accidental、clef、beam 与曲线/位置/线型/字体度量/歌词/方向/发夹/调拍号/指法/renderer 样式入口。`ScoreDocumentSpanMatching` 的唯一源关联内核及格式关系归 SDK；PianoNotation 保留布局、嵌套、裁切、墨迹和真正钢琴显示默认，Core 不推定产品为钢琴双谱。Curve、NoteLine、DoubleTremolo 的已关联 source-span→中立 note occurrence 绑定及 BeamOccurrences 唯一留 Core，SDK 不计算同义最终绑定；DirectionLine、Ending、Wedge 的 measure continuity/格式 traversal 留 SDK。NoteLine 原 attributes 相等判断改为 typed 关系或稳定关联身份；保留 Core 无 plan 的静态 occurrence，不按“performed”名称误判为实际演奏时间算法。

依赖实际显示集合的关系留唯一记谱布局位置：SDK 提供 tuplet 的 typed role、规范化 group/number、display 与来源，Notation 在既有 hidden IDs、printsStaff、repeat ink 等真实布局过滤后执行原 stack、嵌套与孤立端点处理；不在 SDK 或 mapper 预配对后裁剪，也不复制几何过滤。歌词的 declared verse、ordinal 默认 verse、syllabic 与 automatic/显式 extension 由 SDK 解释；别名唯一性仍按当前 notes、映射后的 display staff 与 voice 在 Notation 决定，自动延伸终点保留实际 anchor、可见性、墨迹、尺寸与结构连续性判断。两处只消费 typed 值，不重读 XML token，不引入候选图或跨层回调。同 part/tick 的 sound/metronome 优先级、书写 last 声明及来源/staff/placement 归属仅依赖格式声明，原 parse→merge→structure 顺序仍由 SDK 唯一保持；产品不为保留全部原始声明而重建这段格式合并。真正 part 选择、profile 与演奏速度策略继续由产品负责。

必要 opaque provenance 只用于真实身份/归档，不驱动音乐/绘制；不复制 Core 改前缀，不新增共享底层包规避零 MusicCore 依赖。新 typed accidental/fingering 外观由 SDK→mapper 进入既有非 Codable 的 `ScoreNoteAppearance`/`ScoreFingeringAppearance`；保留 `ScoreWrittenPitch`/`ScoreFingering` 既有 wire 及值相等契约。仅从 CodingKeys 排除新字段仍可能改变合成 Equatable，必须核对现有重新 prepare 源曲谱后的 `prepared.performancePlan == decoded plan`；不在 Core decoder 解释 opaque token 补齐外观，不以填空或放宽比较绕过。本轮未批准 plan/export wire 或 SHA 变更，43 条 oracle 的单字段来源修复不提供此授权。

源数量与派生投影分开：保留全部既有 duration/divisions、backup/forward、offset、attack/release 等原 token、精确值、单位和显式/缺省状态。产品显式选择并传入解析分辨率（当前可请求 3840），SDK 不引用 Core 时基；SDK 唯一的 note/backup/forward/offset 状态机执行格式时间投影并保留原 units/divisions。保留 duration 逐事件 rounded、direction offset `.toNearestOrAwayFromZero`、attack/release 整数截断三种原量化口径；mapper 不再维护游标或执行第二遍量化。保留不可变来源、MXL 身份与不经重序列化的 timewise 视图；整树、冗余索引及公开 replay 按真实消费者收敛，不要求永久保留，也不以其代替类型化能力。原字节/容器/source 身份比较与类型化文档、筛选及结构结果的语义比较分别定义；同源但 typed 字段、part 选择、visit/time 或剩余结构指令状态不同的结果，不能只因 sourceXML/container 相同而判为语义相等。筛选与结构处理必须使用传入的 typed 值，不能重读来源覆盖受支持的程序化修改；复用现有比较/断言入口，不另建 Equatable 层或版本框架。

结构输出的表示边界保持明确：SDK 在同 tick 保留当前结构物化产生的稳定访问/输入顺序，不复制 MIDI 换算，也不按来源路径或 part-list 增加重排。只有真正成功物化（`didExpand`）后的产品序列执行原最终 tick/MIDI tie-break；written、no-plan 与任何原样 fallback 不排序，不能从 requested/applied performed 或 approximation reason 猜测已展开。旧 oracle 原件和 golden 不改：SDK 断言访问时间、访问/part 顺序及 typed 事实，映射层对旧 schema 的字段、顺序与 Double bits 保持原期望；新增同 tick 跨音高、rest、未知/未映射 pitch 和原样 fallback 组合，验证这一排序只在正确边界发生。

纠偏保留已证精度、身份和正确分离成果，不全盘回滚、不保留兼容双轨。冻结记录中旧结构物化未传 `hasExplicitDuration`，使源 false 落成默认 true；本任务明确修复此来源丢失，SDK 的源音符及每次访问必须保持原值。在本轮 43 条旧 oracle 比较中，该字段是唯一已批准的差异，不为旧输出保留兼容错误；新增独立来源不变断言及映射比较，其余旧字段不放宽，不把静态调用者分析写成 Green。同次受限读取、Data 入口限额等本任务新增约束须单列真实新旧验证，尤其核对限额、tie/tied time-only 资格与取消/语法/节奏/metadata 错误的组合优先级；不能把未知差异自动纳入已批准的来源修复。

`staff-details` 未指定 `number` 时按 [MusicXML 4.0](https://www.w3.org/2021/06/musicxml40/musicxml-reference/elements/staff-details/) 只作用于 staff 1，不能随已物化谱表或调用者默认谱表集合扩大作用域；present-invalid 编号不视为省略。`staves=0` 时保存该声明且 `isPresent=false`，恢复谱表数后继承，与显式 `number=1` 一致；这两项格式纠错由 SDK 唯一负责，单列于 43 条旧 oracle 的 duration 来源许可之外。用 partwise/timewise、空/有音符的下谱、显式 staff 2 与未编号声明交替、跨小节/offset/反复恢复、非法与极大谱表数、实际 alternate 分类及同源 typed 修改核验；原 SDK 测试和普通公开消费者同时保留，旧实现真实 Red 与修后 Green 见[作用域纠错证据](research/p2-boundary-correction/sdk-tests/staff-scope-01/README.md)。

Export 删除旁路另采用[旧 guard 基线报告 §10](research/p2-boundary-correction/guard-baseline/RESULTS.md)的独立纠偏预期：旧 248 条观察中，7 条 mechanical prepare 的误拒改为可 prepare；25 条继续失败，但错误域、优先级或诊断改变。具体 ID 集合只由该报告持有，旧 248 原件和 43 oracle 均不改；这些预期由旧证据推导，仍须新实现逐项实测，不宣称与旧 early-abort 全面等价。机械/R1 的预取消改由 Preparation 入口优先 `checkCancellation`；归档安全错误统一映射 `invalidMXLArchive`，会减少旧 CLI 的 entry-count/ratio 细分诊断，本任务接受该产品诊断变化，SDK 的完整 typed 原因仍保留，所有安全拒绝不得放行。目录输入仍由 Preparation 归类为 `scoreFileUnreadable`，原因如实保留 SDK 的 `sourceIsNotRegularFile` 安全错误摘要；generic 目录原先的 Cocoa 原因变化另列核销，机械目录使用同一真实原因，不伪造旧 `NSError`。此项独立决策不扩大 43 oracle 的 `hasExplicitDuration` 单字段差异，也不授权 plan/export wire 或 SHA 改变。

在本任务内完成消费者、独立测试、旧 API、失效 import 和 manifest 边的替换与删除，不保留兼容转发。
P1 已实现的源属性、演奏行为、书写墨迹与身份保留，不能以完成全 MusicXML 规范或新增记谱语义作为本任务前提；不要覆盖尚未实现的第 83 批。若本任务首先改变真实曲库文件校验或导入事务所依赖的契约，须在改变前补齐 [P1 用户导入/删除基线](plan-p1.md#p1-t1)，而非机械等待 T4。原已冻结输入和测试期望不因新的 API 形状重新定义；保真修正有独立证据并保持实际产品语义。La candeur held-out、R1 T22 与记谱第 83 批继续暂停，不覆写原 Red、候选或历史状态。

验收沿用[独立能力验收](../../../docs/testing.md#independent-capability-acceptance)，以 P1 冻结版本的独立能力为下限。原始精度、Unicode、异常/损坏/大压缩输入、格式与产品错误、非钢琴、谱表及全部已支持规则继续逐项复验；MusicCore、MIDIFile、MIDIIO、PianoNotation 独立性保持；以现行依赖脚本删除 MusicXML → MusicCore 例外。

1. **实际独立能力**：隔离目录仅含 MusicXML、ZIPFoundation 及必要系统库，使用独占 build/module cache。真实外部消费者只普通 `import MusicXML`，静态引用并实际执行全部既有类型化能力、既有子集内任意合法 part 筛选及三种结构模式；覆盖 XML/MXL、partwise/timewise、非钢琴、源关联、精度和 typed 错误，不使用 `@testable`、重新导出、原树重解析或产品内部 helper。消除公开 Core 类型和正式/测试依赖，不以独立编译替代功能。外部消费者同时覆盖第 3 项同源不同 typed 结果的反例与原样 fallback 正例，不能仅凭来源相同核销公开语义能力。同时验证二次/分阶段展开消费当前 visit/timing/remaining 指令并按旧规则产生结果，筛选保留选中项的当前访问与指令状态，不从 source 重放已消费内容。
2. **原断言归属**：按原 23 个 SDK 测试文件的 71 个定义、602 个 `#expect` 和 78 个 `#require`（共 680 个静态宏）逐条件建立 SDK、中立规则与映射对应；保持原输入、参数化条件和原期望，不用较弱子断言核销完整条件。提取上层既有 parser、rhythm/错误、Written*Projection 等格式断言的 SDK 覆盖；这些静态数不冒充实际执行数，不将全部测试迁产品取得绿色。
3. **43 条旧 oracle 双层比较**：旧入口真实冻结的 32+5+3+3 条全部保留，暂停方向正式资源曾仅复制 40 条，最后 3 条补充证据同样必须进入验收。每条同时验证 SDK 类型化格式事实及唯一 mapper 对旧 schema 的全字段对应，含 Double bits、nil/显式 0、顺序、身份、稳定 wire tag、错误优先级与 fallback；旧原件不改。复用既有 `materializer-programmatic-occurrence` programmatic oracle（含 `emptyFallback` 分支，仍属原 43 条），构造同 source 但 typed 字段、part 选择或 visit/time 不同的输入/结果，验证现有语义比较区分差异，筛选与结构处理确实使用传入 typed 值；无变化 fallback 的完整 typed 结果和原 source 身份同时保持。仅对已批准的 `hasExplicitDuration` 来源修复逐字段列出差异和新增正确断言，其余结果不放宽。暂停新入口另有 3 条 metadata-fallback 真 Red，保留原失败及输入身份，后续取得真实 Green；原树中仍存在元素不算修复。
4. **能力与依赖反例**：保留原 checker 29 项正反例的目的，增补真实违规依赖、条件/重新导出 import、公开 Core 类型泄漏、外部消费者意外获得上层模块、类型化能力被移走或降为 raw 的最小失败反例；只改隔离夹具，保存实际非零退出与对应诊断，不新建平行门禁框架。
5. **完整工作量和生产接线**：以冻结的同字节 1000/10000-note 输入比较完整 typed parse、结构物化、映射和 prepare 的各阶段及总成本、峰值内存、限额、取消和最终结果，区分测试进程 wall time 与解析耗时。实际 `PracticePreparationService`、Notation、Library 和 PerformanceExport 消费同一 SDK 结果；adapter 无 XML 解释分支。按上述 guard 基线逐行核对 7/25 条纠偏预期及其余保留项，另覆盖全源 rest、unpitched、grace、未映射 pitch 类别及未选 part 的 presence；原观察测试通过不等于 248 条新业务结果通过。五曲语义/物理事件/记谱、归档与已有视觉证据不退化；所有受影响独立包、产品与 Host 的完整适用回归按阶段验收执行，原失败和未覆盖条件如实保留。独立保全原 plan/export 编码与 roundtrip、prepared/decoded plan 相等、typed appearance 的真实制谱链，不能只以 SHA 未变核销外观或值语义。

逐符号职责与原断言依据见本 Feature 的 [职责清单](research/p2-boundary-correction/responsibility-inventory.md)、[SDK 能力审查](research/p2-boundary-correction/sdk-capability-review.md)及 [Core 边界审查](research/p2-boundary-correction/musiccore-review.md)；它们是冻结审查证据，不替代上述现行契约与真实验收。

<a id="p2-t1-acceptance"></a>
#### 本次验收决定与后续复用

独立 SDK 的能力核销使用普通 `import MusicXML` 的真实外部消费者；同源不同 typed 值、三种结构模式、原样 fallback 和来源精度均保留独立断言。
SDK 公开能力与产品映射、完整 prepare 和原生表现分别验收，不能以某一层的通过替代另一层。职责及原断言证据仍使用上文入口，最终交叉结论见[独立终审](research/p2-boundary-correction/blind-final-review-01.md)。

Export 的 tie `time-only` 矩阵按[已批准的 guard 合同](research/p2-boundary-correction/guard-baseline/RESULTS.md)同步：保留原 144 组输入及源字节断言，仅注释控制和 SDK 未识别的前缀 partwise 元素成功（48 组）；非前缀及 timewise 已识别声明仍拒绝（96 组）。该同步修正 T1 遗漏的测试预期，不扩大 SDK 识别范围或增加 XML 解释层；旧 32 分支失败保留，历史归因来自冻结同类 raw 观察及旧／当前源码的明确分支，并未重跑旧版整个 144 组合。当前工作树的实际复验另记回执，不冒称 T1 提交时已通过。

纸面严格相等的既有失败不改为通过：正式 202 定义仍为 201 pass／1 fail／2 issues。
冻结 P1 对相同 medium 输入本已产生两类完整原图；当前异常 baseline 精确命中其中一类，同参数的六个 sample 全部逐字一致，支持本次迁移的有界非回归判断。
原正式失败未保存的两份原图不能由后续实验回填，renderer 内部非确定性的具体根因仍未知；保留原断言、golden、退出状态及[记谱证据](research/p2-boundary-correction/notation-integration/checkpoint.md)，不加预热、容差或重试。后续若改字体、几何或映射，按实际影响补验，P5 最终整合验收仍须执行。

性能按[完整成本证据](research/p2-boundary-correction/integration/capacity/mapping/projection-reuse-01/RESULTS.md)有界核销：重复投影和两处 mapper 取值已清理，固定 fresh 对照保持整个 projection、plan 与 wire 等价。
首投影仍高于旧 P1 历史样本，最后一轮 lifetime peak 也有上升；跨窗口／构建后端的差额不作精确因果归因，单次观察不承诺稳定收益，完整 prepare 更快不自动豁免阶段成本。
独立审查未发现可达功能、限额或复杂度合同的违约，未实施的 SDK canonical 优化候选不因此扩成新验收前置。

已验原生导入／删除与非零定位、播放／暂停／恢复证据仅按源码影响和事实等价复用，不冒称最新 binary 已重新完成 GUI；Host 原失败与跳过项继续保留。
PCM、模拟器与静态身份验证不代替实体头显、物理听评或另一音路；本次未修改这些资源行为，R1 T22、La candeur held-out 和记谱第 83 批继续暂停。

<a id="p2-t2"></a>
### P2-T2 · 建立唯一中立演奏计划与调度

本任务迁移起点中，`ScorePerformancePlan.swift` 的 order 是 MusicXMLOrderSelection，`ScorePhysicalKeyPlan.swift` 依赖解释 profile ID 与规划记录，`PianoPerformancePlanPreparation.swift` 把 Gate、FingeringPlanner 嵌套参数与结果直接存入 plan；`AutoplayPerformanceTimeline` 混合音频事件与 advanceStep/advanceGuide，`PianoKeyContactTimeline` 接收 PracticeStep/Guide。仅移动这些文件会造成反向依赖。

将格式中立的 `ScorePerformancePlan`、物理 stroke/owner、音乐解释结果、机械事件/gate、规划配置/结果中需要随归档保存的值与时间换算、事件排序/区间状态及序列构造归 ScorePerformance；已有通用事实继续归 MusicCore。拆出实际可持久化参数和值的唯一类型所有者，让引擎消费它们而不是让计划依赖求解器嵌套类型。MusicXML 先独立提供类型化结构访问和源指示；上层把已解析结果与产品选定的 order/profile 映射为中立值（T4 再迁入 ScorePreparation），不重做格式导航、源作用域或端点关联；ScorePerformance 的计划、输入和结果类型只表达中立事实及已确定的调度决策，不能因保存规划结果而拥有求解算法、格式专有解释、产品策略或活跃播放时钟；归档确需的来源与 profile 身份用中立标识表达，不丢失可追溯性；已选结果必须有明确单位、身份及失败语义，不以空值或假结果消除求解依赖。保持现行编码字段、ID、SHA、数值与失败口径，不复制同义模型或另起时基。
MusicXML 的 tempo/sound/metronome 声明、单位、offset 与作用域由 SDK 解析，最终速度选择和解释策略留实际产品所有者。只消费中立 tempo/时间事件的积分与换算才归 ScorePerformance，不按文件名整搬或复制格式规则。把 `MusicXMLTempoMap` 中满足这一条件的通用演奏时间算法、`AutoplayTimelineTimeSchedule`、`PerformanceRangeStateResolver`、`PerformanceTransportReducer`、`PerformanceRange`、`PracticeSequencerSequenceBuilder` 的实际共用部分收敛为唯一事实调度；MIDI 文件编码留实际输出适配入口，消费 ScorePerformance 和 MIDIFile，不让中立事实依赖具体文件格式。`PianoKeyContactTimeline` 中可独立表达的已调度接触事实与练习 guide/step 映射分开；保留演奏、谱面或求解确有需要的时间范围及手别，高亮为呈现投影，删除仅服务旧业务的 steps/guides。按现有调用链把通用调度与当前实际消费者的错误反馈/必要测量分开，不恢复已退役的诊断模块。保留既有排序、重复同音 rearm、踏板恢复、pause/fermata、tempo ramp、range start、取消以及 source ID。这里的调度是计划时间到确定事件的纯转换，不持有播放器、系统时钟或当前播放进度；P3/P4 负责实际运行时钟与设备生命周期。若本任务首次实际修改定位入口或时钟绑定，先满足 [P1 对真实非零 seek 的迁移前门禁](plan-p1.md#p1-t1)。不要将不同用户会话的独立实际时钟强行合并。

schema 3、physical ownership v6 与 planning v2 是已有受测的值合同，纯一致性校验随值归 ScorePerformance，不因 `r1` 命名整段退回产品或删除。`sourceHandAssignment` 是物理生成时记录的已解析来源偏好，原逻辑 note 另留原谱手别；规划可改变 heuristic 最终手别。保留 helper 优先级、既有 v2 的 algorithm/timing/motion 接受规则、physical issues 的早返回/排序及坏 physical 不回退；未来产品默认不得静默改变历史合同。profile 选择、时值策略及 rearm/fermata 生成仍归产品，通用 timing/planner 参数能力和算法不受 v2 归档接受域限制。值校验不重算 gate 秒或 configSHA，也不认证实际键盘，不能替代 Archive 整链校验。验收补来源手别分支及篡改、planned/unplanned/config/gate/provenance 组合的精确 reason/顺序和独立消费者拒绝坏计划，见[职责与验收细化](research/p2-score-facts/README.md)第 2、6、8 节；现有有效输入基线不替代这些反例。

`AutoplayPerformanceTimeline.EventKind.advanceStep/advanceGuide`、`PianoKeyContactTimeline` 的 guideID/stepIndex 以及 `LoadedRecital.notationTick` 对 `schedule.scheduledCursorEvents` 的 `.guide` 筛选是实际耦合点。由同一已调度时间线直接导出实际演奏游标和 score tick，谱面呈现消费该游标，保留 pause/tempo/range 边界及高亮，不构造假 step/guide、不另建时钟或重算演奏。删除练习专用 step 索引、推进状态及只为退役行为存在的计数；真正可独立使用的手别、范围、复奏与通用重触键规则保留。规范物理演奏计划不经旧 transport 逻辑二次改写，泛用音乐事件的既有必要规则仍需测试。`Tools/PerformanceExport` 的规划来源校验/文件路径在本任务发生迁移时同步更新，不等待 T3/T4。

SMF 输出适配迁入 Shared/Audio 后，三个前置错误的唯一类型为 `RecitalMIDISequenceBuilderError`。旧 `Practice.PracticeSequencerSequenceBuilderError` 的 Swift 限定类型名及自动 NSError domain 随实际编译宿主分别变为 `HappyPianistAVP.RecitalMIDISequenceBuilderError`、`HappyPianistMac.RecitalMIDISequenceBuilderError`；只允许这两个字段的上述明确替换。`invalidChannel`／`invalidTimestamp`／`invalidMIDIValue` 的 case、优先级、描述、failure/recovery 值及 NSError code 0／1／2 保持，`MIDIFile.MIDIFileEncodingError` 的全部字段、track/index 原样比较。不制造兼容错误域或 typealias，不宽泛忽略错误字段，不改旧 c01 输入及观察。通道事件的每个位置时间与 ID 查询的 last-wins 分别保真；退休导航载荷带来的非归档 ordinal 差异仍只按既定边界处理。旧 stepRange 与 tickRange 独立造成的范围外、仅含 advanceStep 的已调度 tick，在删除步骤后不再是已存事件边界；其任意 tick 查询秒数必须逐位保真。不得恢复虚假事件或忽略其它边界差异。

验收：现有 MusicXML → 准备 → plan → MIDI/音频事件、谱面高亮、物理键门及离线归档字节或规范化逐字段等价（不可避免的可重建差异明确解释并重建同版资产，不改 SHA 冒充旧结果）；全部适用手别、范围、速度、循环、复奏、延音、跨声部、异常时基与播放边界。中立调度可直接从真实计划生成音乐与机械事件而无需 Practice step/guide；Shared/Recital 与 PerformanceExport 的完整准备入口在 T4 同步收敛。无硬件的最小 ScorePerformance 消费者独立使用，不链接接触 QP、RealityKit 或宿主。

<a id="p2-t3"></a>
### P2-T3 · 将指法、人体运动与接触求解收敛为专业引擎

迁移 `PianoFingeringPlanner`、`PianoJointFingeringPlanner`、`PianoFingeringKeyboardLayout`（及真实几何适配）、`PianoMechanicalContactTimeline` 的机械规划、`PianoPerformancePlanPreparation` 的规划行为、`PianoHandKinematics`、`PianoHandContactSolver`、`PianoCMCCorrectiveField`、`PianoContactGeometry`、`PianoSurfaceContactReview`、`PianoSkinSurfaceReview`、`PianoHandSurfaceConstraints`、`PianoWristTrajectory` 及 `PianoContactQP`/C target。用已经确定的 ScorePerformance 值输入输出解开 guide/step 与格式依赖，显式传真实键面、手型参数、已选时序和必要取消预算；引擎拥有通用几何、运动学、机械约束及规划规则，实际模型/骨骼/键面提取与 SDK 对象绑定留原生适配层，不能以移除 RealityKit import 为由把规划算法移入产品或研究工具。不以角色名或曲名选择算法。
移动相关独立测试、C 依赖、头文件和许可、实际工具与研究调用方；逐项检查 `PracticeTests` 和 Native Host 的 @testable 接入，独立引擎不依赖库、UI、ARKit/RealityKit、模型服务或 Practice；Accelerate/simd 等数值能力保留。既有逻辑和容差不变，不在本任务修 T22 的碰撞缺陷或追求新轨迹。将原位无用实现及桥接在实际替代后删除。

当前五份现行曲目归档的 `performanceSchemaVersion` 都为 2、profile 为 `r1-piano-physical-ownership-v6`，`RecitalArchive` 只接受完整物理演奏合同；不再维护旧归档生成路径。`Tools/PerformanceExport/HandAllocationProbe.swift` 的 widePolicy (`wide-chord-highest-note/v1`)、`initializeReleases`、`preparePhysicalReleases`、旧可选 schema/机械 gate 重写以及 `FingeringProbe` 的 `--initialize-release` 是第二套可改写演奏事实的遗留入口，且当前默认 widePolicy 与规范物理计划不兼容。核对实际调用脚本和暂停候选的真实接续需要后，在 T3 删除无当前需求的旧生成、CLI 选项、默认策略、专用测试和文档；保留历史归档作证据与必要拒绝用例，确有研究用途的指法比较仅做只读诊断，不能修改或替代正式计划。不把独立通用音乐解释能力误作向后兼容。机械 gate 与 release 由唯一引擎输出，`SourceCandidate.initializeMechanicalGates` 不再成为独立改写路径。T2/T3 每次移动都同步 `HandAllocationProbe`/`FingeringProbe` 中硬编码的旧 Practice 源文件路径及来源验证，保持原候选身份可追溯，不修改历史 SHA 冒充新结果。C 的 `Compiled/*.c` 为现有 Vendor 源的编译包装而非第二份算法，按真实编译/许可关系迁移，不重复实现或无故拆包。

验收：独立引擎构建及全部规划/接触/运动学/连续路径测试通过原基线；冻结相同真实谱、键盘、候选/约束、成功和失败状态及数值（对有浮点容差的测试沿用原阈值），相同 QP 条件、取消/预算/不可达不伪造成功。欣赏归档、原生研究调用和 PerformanceExport 实际消费新入口；纯引擎最小外部消费者不启动 App、不加载角色资产。更新同一依赖门禁并以反例验证旧依赖不能重新进入。

<a id="p2-t4"></a>
### P2-T4 · 收敛曲谱准备并退役旧 Practice 模块

真实路径是 `PracticePreparationService.prepare` 读源、解析、钢琴逻辑乐器选择/结构展开、路由、速度/力度/踏板/装饰解释、`ScorePerformancePlanBuilder` 与书写/guide/step 投影。欣赏 `RecitalArchiveLoader` 的 `LoadedRecital.prepared: PreparedPractice`、`prepareExportSource` 与 Library 均消费不同子集。
以该入口拆出唯一 ScorePreparation 业务适配。逐项审查 `ImportedMusicXMLFile`、`MusicXMLLogicalInstrument`、分类/选谱、HandRouter、MusicXML*解释器、`ScoreTimingScheduleBuilder`、`ScorePerformancePlanBuilder`、`ScoreNotationProjection`、`Written*Projection`：格式解析、源关联及属性恢复按 T1 留 MusicXML，输入中的格式作用域和原始 XML 已解释完成；通用音乐规则留 MusicCore、中立调度归 ScorePerformance、手别/指法/接触算法归 PianoPerformance、产品选择及模型映射归 ScorePreparation；不能将整个旧 Practice 或 MusicXML* 文件群搬进新 target。Imported 文件身份、路径及事务归实际文件/曲库所有者，不以旧准备错误耦合业务。`SongLibraryEntryResolver` 对 Practice 的实际依赖主要是 `PracticePreparationError` 和 `PracticePreparationErrorDetails.safeErrorSummary`；直接归位文件解析/读取错误和现有 `SongFileStoreError`，无需引入全局错误层。`RecitalArchiveLoader` 与 `prepareExportSource` 为准备参数伪造的 `ImportedMusicXMLFile.importedAt` 等曲库元数据不属于音乐准备身份，以真实源 revision、分谱与准备参数完成复用，保留 Library 的实际文件事务。`LiveAppGraph`/`MacApp` 中只供旧业务使用的 stepBuilder 及默认练习配置同步删除；已有归档测试所需的注入入口按实际使用保留，不新增工厂、注册中心或通用 DI。
分别提供真实消费者所需的文件校验、静态书写准备、中立演奏准备及由实际消费者组合的完整演奏规划。曲库文件校验不要求谱面投影成功，产品支持范围内的合法静态乐谱不因无可演奏步骤或物理规划失败而被拒绝；保留现行曲库导入策略、格式验证和事务语义，不因格式 SDK 支持合法非钢琴文档而扩大产品导入范围；不提前构造 guide/step。`ScoreNotationProjection` 当前适配入口要求演奏 plan，而 `PreparedPracticeWrittenNotation` 先消费 plan 再重建一次书写投影；复用 MusicCore 已有的无 performedOccurrences 书写初始化语义，先建立唯一书写事实，再按需关联真实演奏 occurrence，保留全部源诊断和纸面谱。无需假 plan、二次书写投影或新静态看谱 UI。现有无归档曲目的静态舞台预览仍保持原行为。`MusicXMLRealisticPlaybackDefaults` 的旧练习默认与仅对固定产品路径恒定的开关随调用方收敛，不删除独立使用者真正需要的解释选项。以职责清晰的实际入口替代 `PracticePreparationService` 和 `PreparedPractice`，保留 R1 需要的演奏事实、小节、来源身份与必要领域错误，同时保持独立包的非 R1 既有能力。
删除 Practice 前，先将其中仅依赖 Foundation 的 `RecitalStageConfiguration` 及现有配置校验测试迁至 HappyPianistCore 的独立 `RecitalAssets` target；同步迁移 Shared、`Tools/PerformanceExport/StageSelection.swift`、Host 配置测试等实际消费者的 import、manifest 和 Xcode product 依赖。该 target 只承载现有不可变资产合同与校验，保持编码字段、文件身份、路径边界和 Debug/Release 研究资产规则，不引入渲染、准备或求解依赖。P3-T1 在此基础上接续原生钢琴、人物和舞台装配，不再承担阻塞旧模块退役的配置抽离。
T2/T3 已替换的旧 step/guide、旧算法、CLI 和仅供它们存在的测试必须在各自任务内删除；T4 只清除剩余 `PracticePreparationService`/`PreparedPractice`、练习专用类型与整个旧 Practice target、过时测试 target 和项目链接，不留下空 target、兼容转发或 @_exported。
P2-T2/T3 已先分离共同事实与求解能力；本任务迁移格式适配和准备入口，使产品组合依赖方向成立。每个交付单元均可编译，不用临时循环或长期 re-export。Library 的导入事务只调用文件格式及产品导入所需的检查，不因复用错误、路径解析或聚合准备结果而链接专业求解器；静态记谱/共同准备 target 亦无 PianoPerformance/CPianoContactQP 传递依赖。若现有单个 target 无法满足该边界，优先把规划装配移到已有欣赏/离线入口，而非新增任意层。Shared/Recital 和离线工具显式组合已准备的中立事实与所需专业求解，不重复解析或另建计划，不以空或假练习会话绕开要求。

验收：真实曲库导入/静态看谱/欣赏匹配与离线工具按各自输入接入；相同书写、演奏及来源事实与冻结 baseline 等价，保留原有失败语义、取消、事务及必要领域错误与测量。独立静态记谱不初始化播放器、设备或数值求解；实际 manifest/target 传递闭包及最小 Library/静态看谱消费者的构建与链接确认不含 PianoPerformance、CPianoContactQP 或无关运行时，不以条件调用或懒加载冒充编译隔离。真实准备不生成第二套演奏事实。RecitalAssets 仅依赖 Foundation，独立构建及迁入的配置测试通过；Shared、离线导出与 Host 的现有配置消费者直接接入，原资产编码和校验结果不变。删除 Practice 后双端与实际工具仍可编译，manifest、源码 import 和测试成员中无空壳或转发依赖。

## 阶段验收

本阶段各模块同时满足[独立能力保全](../../../docs/architecture.md#independent-capability-contract)，不通过把能力迁回产品、研究测试或宿主来消除依赖。

逐任务更新 `Tools/Build/check-spm-dependencies.py` 实际 target 传递闭包规则（不仅 package allowlist），在对应边界落地时验证 MusicXML 独立、ScorePerformance 不依赖 PianoPerformance、Library/ScorePreparation 不传递链接求解器，且生产不导入测试资源；沿用既有检查与最小反例，不另写通用检查框架。逐任务运行受影响独立包及现有 `NotationIntegrationTests`、`PracticeTests`、`LibraryTests`、真实 Host、归档与离线生成测试；核对旧 Practice 模块与无消费者接口彻底退出；全量运行所有现有包（含新两 target）及 dependency check。保留 P1 冻结事实、已存在的缺陷和实际验证条件。五曲书写/演奏/机械时序、源身份、音频序列、规划、动作采样等价；新增包没有隐式导出、双份事实、循环、仅测试能使用的生产接口或未迁移消费者。按 P1 基线与通用验收指南核销适用条件与缺口，阶段审计 Go 后进入 P3。
