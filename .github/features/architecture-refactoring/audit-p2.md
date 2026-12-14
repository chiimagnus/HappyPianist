# P2｜阶段审查

审查对象：[P2 实施计划](plan-p2.md)、[Feature 需求](idea.md)及[独立能力契约](../../../docs/architecture.md#independent-capability-contract)。
实时任务状态仍以 `todo.toml` 为准；本文件是唯一正式 P2 阶段审计，不另建任务看板。
审查日期：2026-12-13。阶段源码 HEAD：`c4de190c7c87ca6d683d09a186d18b3b2f00f0d1`。

## 结论

**结果：Go（P2 阶段终审）。本阶段架构交付与必要验收已满足，可交回执行流按原计划进入 P3。**
未发现新增 High／Medium 产品缺陷或未完成的 P2 必要技术门；本轮唯一 Low 研究说明时点漂移已修正并读回，当前无 Open finding 或未解决的阶段阻塞。
本轮审查覆盖 P2-T1 至 T4 的职责、公开能力、真实接线、删除、适用验证及原子提交，未用 phase-complete 或测试总数替代阶段判断。

本阶段交付的事实是：MusicXML 独立保有既有类型化格式能力；ScorePerformance 不依赖求解器而拥有真实计划与调度；PianoPerformance 拥有通用规划与数值求解；Library、静态准备和完整演奏各按真实需要组合。
旧 Practice target、兼容转发、step／guide 及旧改写规划的工具路径已经退出。
这不授予 R1 人物演出、专业记谱确定性、实体设备或整个 Feature 的完成结论。

本审计复用已经独立核到源码、原始数据、日志、xcresult 和实际后效的证据，仅补充读取阶段契约、原断言索引、原始比较范围、提交后 Git／Todo 身份及当前说明。
没有重新构建、运行产品测试、操作设备、启动候选或修改实现／测试／期望／Todo／index。
代码定位及调用链沿用本轮已先行完成的 CodeGraph 逐字审查；未重复 sync。
最终交回执行流，P3 尚未实施。

## 提交、任务与复用身份

| 任务 | Todo 绑定的真实提交 | 交付及阶段核对 |
| --- | --- | --- |
| P2-T1 | `e9f693cfc404e067985d2ca6c44a2398c64b1093` | 完整 typed SDK、Core／Notation／产品边界纠偏；当前整个 MusicXML package 与此提交无文件差异 |
| P2-T2 | `04b5a4fd097755c67808980f3ed422dac863651c` | 唯一中立调度；前置归档值单元为 `1f8e4fe6`，原有 ScorePerformance 源／测试此后未改 |
| P2-T3 | `c4a4160843c62e220ec33b979357c147e13bd2e8` | 独立引擎及旧工具生成退役；前置引擎单元为 `1879b99b`，原有求解／C 源及测试此后未改 |
| P2-T4 | `c4de190c7c87ca6d683d09a186d18b3b2f00f0d1` | RecitalAssets `77dea53b`、Library A `9ef78ea9`、中立规则／路由 B `12c416fa` 与最终准备 C 全部落地 |

独立身份交叉核验使用实际 Git tree／blob 和 TOML 解析值，不只读取提交消息：四个任务均为 completed，上表及 note 中的子提交均存在且为当前 HEAD 祖先。
P3-T1／T2／T3 均为 pending，commit／note 为空；current_task_id 为空。
当前 Todo 为13,421字节、SHA256 `20e9a3272ffb4e9104d161608f58d68601573096215362792279971fd81411b5`。

C 唯一父提交是 `12c416fae6840512b0a600abe4a81c6042e80c7c`。
实际提交的264路径与 [candidate](research/p2-preparation/final-delta-c01/commit-c-candidate.json)、NUL 清单及[提交回执](research/p2-preparation/final-delta-c01/commit-c-receipt.json)精确一致；201个 blob 逐 SHA 匹配候选、逐字等于工作树，63个删除路径在 tree 和工作树均不存在。
Todo 不在代码提交中；提交回执的实际 argv 为一次 `git commit --only`，exit0。
candidate SHA 为 `ac41cabce9a19fbe29531d6c72470cc4454788eacf0031c9fecc69a7d107cf5d`，提交回执 SHA 为 `c5b9730f2f85eda319519c66d69bd556f5fc7d3e8cf98f02ae4162a2c2aed1b1`。

审查时 Git 仅有 Todo 的 MM 状态：index 保留原 `f1badb48…`，工作树已更新上述四项任务状态信息。
完整 TOML 对象差异只有 current_task_id，以及 T4 的 status／commit／note；不是源码漂移，也不是本审计执行了暂存。
读取前后 index 字节与元数据不变。主执行流已取得 validate 与 phase-complete P2 的 exit0；本审计仍以实际任务对象、提交和下列证据决定 Gate。

本轮只读 Git 差异还确认：PianoNotation 自 T1 后只改 README；ScorePerformance 后续只新增 B 的 ScoreHandRoutingInput／ScoreTimingSchedule；PianoPerformance 后续只新增 B 的 PianoHandRouter 及其测试。
这些新增能力有 B 的真实公开消费者和当前完整包门，不能把“原求解源未变”误写为整个新包未变。

## 任务与判据核销

### P2-T1：类型化格式能力留在独立 SDK

当前 MusicXML 的正式与测试依赖均不含 MusicCore。
SDK 独立拥有 XML／MXL 输入安全、源身份、typed 文档、声明／缺省／作用域、端点关联、属性恢复、part 筛选与三种结构模式；外部消费者无需重解析原树。
Core 保留精确显示时值、音乐身份、已关联跨度与静态／实际 occurrence；Notation 在真实可见性过滤之后执行自身布局、tuplet 和歌词关系；产品只做 typed→neutral 映射及选谱、profile、速度／力度策略。
这与[当前架构](../../../docs/architecture.md#target-package-boundaries)及实际消费者一致，没有用 raw tree／token 或产品 parser 代替 SDK 能力。

| 必要判据 | 实际依据与结论 |
| --- | --- |
| 普通外部消费者 | [staff-scope 验证](research/p2-boundary-correction/sdk-tests/staff-scope-01/verification.json)承接原66定义并实际完成72定义／142实例；普通 import、独占缓存、SDK／ZIP实际编译链接，并拒绝 Core／产品路径及网络借用。当前SDK与T1提交相同，执行后EOF纯空白桥仍按原记录保留 |
| 原断言完整归属 | [semantic-ledger](research/p2-boundary-correction/sdk-tests/semantic-ledger.json)的23份冻结文件 SHA、71定义、680个唯一宏ID及原文SHA已重新核对：602 expect＋78 require；642格式断言与38跨层表达式分属实际接收方。38组由13个产品测试文件、21定义保留原输入和完整表达式；计数只作追溯，不当运行次数 |
| 格式与中立／布局矩阵 | 原 Core／Notation 的词法、源关系和最终布局分别归位；原无 plan 静态 occurrence、tuplet 可见性后配对、歌词实际 anchor、精确节奏推断仍有唯一 owner。原始输入和参数保全见[输入核对](research/p2-boundary-correction/sdk-tests/original-input-integrity.json)，未把测试全搬到产品取得绿色 |
| 当前 typed 值、筛选与结构 | 普通消费者和43 oracle覆盖同源不同 typed／part／visit／timing、二次／分阶段展开、当前剩余指令、无变化 fallback；筛选不重建原谱，失败不提交部分展开。成功物化后的产品最终排序与 written／无计划／原样 fallback 分开 |
| 严格旧值比较 | [43条原始比较](research/p2-boundary-correction/integration/oracle/verification.json)为42条旧schema全同，另1个 materializer-programmatic-occurrence 仅两音符的同一字段 hasExplicitDuration 从错误true恢复为源false；320个原引用有效、无未解释差异。后续[43 typed＋93 projection复核](research/p2-boundary-correction/integration/capacity/mapping/projection-reuse-01/style-reuse-functional-verification.json)保留完整数据及原顺序 |
| 能力丢失反例 | [隔离负例](research/p2-boundary-correction/integration/sdk-capability-negative/receipt.json)只把副本的 timeSignature 访问改internal：SDK构建exit0而未改消费者编译exit1，实际诊断为不可访问。两日志SHA已重核；生产前后相同，证明仅能编译SDK不足以核销公开能力 |
| 工作量与容量 | 冻结1000／10000-note输入分别核typed parse、结构、映射、完整prepare及峰值，并完成已证重复投影和getter取值清理。[成本原件](research/p2-boundary-correction/integration/capacity/mapping/projection-reuse-01/RESULTS.md)保留首次projection相对P1更高及lifetime peak上升，不承诺每阶段更快 |

获批纠偏分别核销，不扩大为任意行为差异许可：

- `hasExplicitDuration` 只允许上述一字段在两条精确路径恢复来源；不改旧43原件。
- 同次受限读取及 Data 入口原始大小限额、取消顺序是独立输入边界变化；MXL revision 仍取原容器字节，不以重新读取或重序列化代替身份。
- 未编号 staff-details 仅作用 staff1，staves=0 保存声明并在恢复时继承；present-invalid 不当省略。原6定义／12参数／84 issues 的 Red、修后 Green 和普通消费者均保留。
- Export 删除第二 XMLParser／旧 guard 后，产品资格在完整typed解析之后、选部和展开之前检查全源声明 presence。[真实guard比较](research/p2-boundary-correction/integration/guard/verification.json)核198条现存生产路径，50条退役直接guard入口不伪称重跑；原7条误拒、25条错误变化及generic目录原因变化按批准ID保留。
- 原144组 namespace／tie矩阵按既定识别范围为48成功、96拒绝；[实际预期同步回执](research/p2-score-facts/export-namespace-contract-sync-a02.json)不扩大前缀／XSD支持，也不把新通过倒填为T1提交时已通过。

T1 的源声明、precision、unknown、Unicode、合法非钢琴、程序化typed修改、格式错误和保真能力独立验收；PianoNotation 仍只消费中立值。
[原T1终审](research/p2-boundary-correction/blind-final-review-01.md)中的 B1／B2 已有实际闭环；原严格Paper Red、缺失原图与未知内部根因仍按下文保留，未用本阶段新通过抹去。

### P2-T2：计划、时间和调度是独立中立能力

`ScorePerformance` 唯一持有 schema3、physical v6、planning v2 的归档值与纯一致性校验、时间积分、确定事件排序、范围恢复、接触事实和谱面锚点。
它没有活跃播放器、系统时钟、文件格式解释、profile选择或求解器；通用参数能力没有按R1归档接受域裁剪。
sourceHandAssignment 与规划后的最终手别分别表达真实事实；坏physical不回退，原issue早返回／顺序、helper接受域、wire、ID及SHA均保留。
Shared/Audio 的真实SMF适配消费这些值和 MIDIFile；实际播放生命周期留后续运行时所有者。

| 已执行比较 | 最终结果与界限 |
| --- | --- |
| [归档值及独立消费者](research/p2-score-facts/current-values-completion.json) | 2770计划＋2 seed、1860 helper、95配置、93兼容调用；2728坏计划的playback／timeline／contact均为空。真实公开消费者只链接MusicCore、ScorePerformance及自身；新值测试20定义／114实例是当时子单元，不与现64重复累加 |
| [中立调度](research/p2-score-facts/current-schedule-independent-a02-reviewed-comparison.json) | 360组、6116边界、2772计划；唯一退休差异是240个范围外仅由旧step形成的“已存事件可选边界”归nil，任意tick查询秒数仍逐位相同。音乐字段、顺序、ID自洽、锚点及其余边界保留 |
| [Tempo](research/p2-score-facts/current-schedule-tempo-a02-comparison.json)及[负occurrence](research/p2-score-facts/current-schedule-negative-a01-comparison.json) | 19组／57观察／741查询对／399时长；另12组负／零／正occurrence与起止固定组合全同 |
| [SMF](research/p2-score-facts/current-schedule-smf-a01-comparison.json) | 13组，位置、完整kind/source、Double bits、近似记录、完整SMF字节及其余错误全同；三个前置错误只允许明确的Swift类型／NSError domain归属变化。独立探针模块名不冒充App域 |
| [真实Host lookup](research/p2-score-facts/current-schedule-lookup-a01-comparison.json) | 360组、576锚点、2406 tick和7218上下文查询无差异；实际Host定向正式92定义通过，临时探针已逐字恢复 |
| [五曲音乐输出](research/p2-score-facts/current-schedule-five-corpus-a01-comparison.json) | 4059事件、完整SMF字节、秒bits和接触事实与冻结结果一致；归档1951逻辑音／stroke不变 |

原advanceStep／advanceGuide、step索引和练习导航计数已退出；谱面游标由同一调度时间线产生，没有构造假step、第二时钟或重算计划。
旧SMF累计取整偏差和非归档ordinal变化有明确历史边界，不把重构写成新的无损时序保证。

### P2-T3：唯一专业引擎及旧工具生成退役

独立 PianoPerformance 包中的求解target持有指法、几何、运动学、接触、连续路径及QP；C包装、Vendor、头文件和许可随实际消费者迁移。
真实键面、手型、已选时序及预算是输入，资产提取和RealityKit绑定没有搬入纯引擎，也没有按角色／曲名选择算法。
T3原迁移的56个生产文件逐字保持、规划入口仅必要访问调整；当前Git确认原引擎及C源仍无后续改动。
后续B增加的手别路由和纯值输入已独立验证，不能把它们遗漏在旧267定义包门之外。

[公开引擎比较](research/p2-engine/engine-public-consumer-comparison.json)实际核2772次计划验证、1860辅助、95配置、93兼容及真实tiny planner，顶层不一致为0。
其2772行内部playbackStrokeIDs没有为了审查而重新公开；实际播放调度由T2另一条公开合同核销。
B 的[独立审查与原件](research/p2-preparation/b-independent-review.md)另覆盖203,301次旧新中立／路由比较、三个普通import消费者及真实Host接线。
当前完整包门执行64＋282定义／633实例，包含后续新路由，保留原数值与容差、取消／预算／不可达失败。

旧 HandAllocationProbe、widePolicy、release／gate初始化、旧可选schema、第二条重规划及CLI开关已删除。
现行工具只投影唯一规范计划，指法比较为只读诊断；通用非R1解释能力仍存在，历史schema／generic旧生成作为必要拒绝用例保留。
[退役后五曲原件](research/p2-engine/engine-corpus-after-retirement.json)分别真实执行并与既有plan字节相同；源、performance和键盘身份已经逐SHA核到当前文件。
原30音符合同前后候选字节相同，28项正式独立合同包含在42项recital合同中，不能累加为70项。
旧测试错误地从指法1推定左手的首轮失败保留；修正后显式手别和仅指定指法分别核销，没有修改求解算法。

### P2-T4：Library、静态书写和完整演奏各归其实际入口

**A／Assets。** [Library独立消费者](research/p2-preparation/independent-library-20261213/README.md)实际完成XML／MXL导入、事务中重启、冲突取消／替换、resolver、索引与文件重读、删除及再次启动；包括真实权限拒绝、符号链接、损坏index、取消和迟到回调。
fresh客户端实际只编译／链接Library、MusicXML、ZIPFoundation及自身，不能将SwiftPM读取其他manifest误作链接。
同版Host为完整8个Library文件加归档集成，共75定义／135实例通过；C又在实际新App完成系统Picker后的最终用户链。
当前39定义／48实例包门补齐了执行闭包身份，不能以旧ZIP不完整身份代替。

A 的 resolver missing／unreadable改为直接领域错误，SongFileStore合同和事务未改；自动NSError的unreadable code由1变0及描述变化在[原新错误表](research/p2-library/README.md)明确保留，实际用户提示不变。
这不是声称A所有调试错误文本逐字等价。
RecitalAssets已先迁出仅Foundation的不可变配置／校验，原编码、路径边界和Debug／Release资产规则保留；Shared、Export和Host直接消费，7定义／18实例按两源及两个target块同源复用。

**B。** 动态曲线、邻音和整数时值分配归MusicCore，时值结果归ScorePerformance，专业手别路由归PianoPerformance；格式资格、逻辑乐器及产品默认映射仍由产品负责。
原算法阈值、决胜顺序、Double bits、置信度、重复sourceID覆盖与取消位置保留。
公开API合法输入域只补文档，没有额外guard／clamp；原重复实现和旧名已删除。

**C。** `ScorePreparationService.prepareWritten` 经同次SDK读取，直接建立唯一书写投影、小节／属性和原容器revision，不构造plan、steps／guides或ImportedMusicXMLFile。
休止、cue、非整数／超钢琴范围音高及未定grace按真实书写事实处理，多钢琴歧义仍拒绝；没有新增静态UI或扩大Library导入政策。
完整链在 Shared/Recital 和 PerformanceExport 的真实装配点显式组合准备、PianoHandRouter、唯一演奏事实、可选专业规划和投影关联，不借惰性调用掩盖target链接。

缓存不再把虚构importedAt／路径元数据当音乐身份；实际source revision、songID、选谱／order／profile、已验证物理配置／geometry及最终plan仍核对。
真实Host覆盖同字节改名复用与相关身份／配置变化，比较最终plan、双投影及MIDI字节。
加载／音频准备后的取消与失败清理、迟到结果拒绝和最终曲库恢复已有实际链，未新增第二规划缓存。

[C独立审查](research/p2-preparation/c-independent-review.md)已先读生产／测试／manifest／消费者，再重算：
260份完整观察＝173 prepared＋87原错误，72份失败组合＝4成功＋68错误（含36预取消）。
类型变化只逐名允许十个owner，NSError文字精确迁移，六份written各恢复一条旧full已有来源诊断；其他字段、数组、Float bits及错误顺序不放宽。
19个静态输入实际为15页＋4预期错误，另4预取消；动态独立客户端5×2真实计划关联、303事实检查和182完整字段比较通过。
15张音乐图及396,000,000字节provider／RGBA已无损保存并核图，不能把未定grace或未知符头说成新增支持。

静态消费者真实闭包只有MusicCore、MusicXML、PianoNotation、ScorePerformance、ScorePreparation、ZIP及自身，无项目引擎／QP／App／音频运行时。
系统weak libswiftCoreAudio仍存在；零仓库依赖SwiftUI控制程序产生同项，该事实保留，不能按名称机械误判，也不能隐去。

最后三个内部helper访问修饰词仅删除21字节；逆向补回逐字恢复冻结Service SHA，30源／242完整闭包及264候选的其他字节均不变。
修改后普通客户端实际build／run exit0，三个错误及四预取消原JSON逐字相同；ordinary的2118非render节点只差7个Core与5个SDK私有type地址，五SDK路径及三个完整模板已独立审核，render对象和实际首图身份相同。
真实Export Release增量编译exit0，未重复规划。
详见[最终增量](research/p2-preparation/final-delta-c01/verification-summary.json)；原完整包、Host、260／72和原生二进制继续标为三个修饰词修改前身份，不冒称随后全量重跑。

## 阶段共同门禁与实际最终效果

### 完整包与依赖门

以下是按当前源码身份或精确未变更闭包复用的完整目标集合，不是一条同时执行的测试命令。
定义数与实际参数实例分列，重叠历史运行不重复累加。

| 目标 | 定义／实际通过实例 | 当前性及原件 |
| --- | ---: | --- |
| MusicCore | 62／63 | C完整实际运行；[包回执](research/p2-preparation/package-tests-c-receipt.json) |
| MusicXML | 213／494 | fresh完整包，111输入及ZIP0.9.21真实源；[包门](research/p2-preparation/package-gates-c/README.md) |
| PianoNotation | 148／689 | fresh完整包，165输入，含当前Core闭包；同上 |
| ScorePerformance＋PianoPerformance | 346／633 | 两bundle为64＋282，177输入；原汇总器单footer假设失败保留，原测试exit0，没有重跑 |
| ScorePreparation | 148＋5／379＋11 | 旧准备定义与新静态定义分别实际执行；测试源SHA为执行后捕获，捕获后未变，生产另有执行前冻结 |
| NotationIntegration | 202／792 | C本次实际全通过；不改写T1或P1原Red |
| Library | 39／48 | 当前目标完整执行，586输入及实际ZIP0.9.20身份，使用已有package cache |
| RecitalAssets | 7／18 | 两源／两个target块同`77dea53b`，原完整日志复用 |
| MIDIFile | 5／12 | 三项实际源／测试／manifest输入与P1完全相同，原日志SHA复用 |
| MIDIIO | 23定义中21通过＋2跳过／21实跑 | 十九项输入同P1；两个虚拟端点因权限跳过，不能称23个实际通过 |
| RealityKitContent | 无test target | 当前AVP真实构建／资源与链接行核销，不虚构套件 |

合计1198定义，1196通过、2个原权限跳过，3160个实际通过实例。
[统一包门及版本核对](research/p2-preparation/package-gates-c/README.md)保留每个真实命令、日志、输入与binary；本审查已逐日志／叶核对，第三方版本按入口分别列出，不混称MusicXML、HPC、Export和App使用同一ZIP版本。

当前依赖checker实际结果为11 packages／36 targets，57项正反例完整通过。
检查target传递闭包、条件／重导出import、生产测试资源泄漏与退休target／product，不只是package allowlist。
MusicXML→Core、ScorePerformance→引擎、Library／ScorePreparation→引擎或QP及Practice回流都有真实拒绝用例；沿用同一checker，无平行框架。
原件见[实际门禁](research/p2-preparation/c-export/dependency-actual.log)及[57项反例](research/p2-preparation/c-export/dependency-fixtures-final.log)。

### Host、双端、离线与五曲

C实际Host原xcresult合计39定义／98实例，失败／跳过0：Archive／Snapshot33／88、Paper3／3、Corpus1／5、Reference2／2。
选择器与实际叶分别核对，不能写成全部Host suite。
A、B、T2、T3的受影响Host组及已测旧整组按实际源码影响复用；原完整Host Red／跳过仍保留。
C双端实际构建与产物身份已核到 [c-recital](research/p2-preparation/c-recital/commands.json)，不是双端所有配置都在最后21字节之后重跑。

Export的42项现行合同、7项stage选择及Release构建均有完整终态，见[c-export验证](research/p2-preparation/c-export/validation-receipt.json)。
原五曲为萨蒂、巴赫、Op.100 No.2、莫扎特及Peter Bence；源、performance、plan和共享keyboard逐SHA匹配，1951逻辑音／物理stroke及4059音乐事件与各自冻结比较相符。
Host五曲实际加载、完整48kHz双声道PCM、有限性、首尾有效声音和真实pause／seek／end／replay／close已执行。
volume0与离线PCM不证明主观听评、另一物理音路或人物动作；既有归档不重新生成来掩盖SHA差异。

### 迁移后原生 F08／F10

[C原生封存](research/p2-preparation/c-native/native-result.json)与[C独立核销](research/p2-preparation/c-independent-review.md)已经逐动作、观察、文件后效和原始scene核对。
环境为Xcode27.2、visionOS27.2专用Simulator，370输入、119构建文件、5 binary及119安装文件匹配；真实设备／SDK／安装binary均有记录，不能只以命令exit0认定业务通过。
这些结果绑定三修饰词修改前C源及二进制，由上文精确逆变换及后续消费者验证衔接到提交。

| 原生门 | 已实际完成的最终效果 | 证据边界 |
| --- | --- | --- |
| F08用户XML／MXL | 正式Picker选择自有文件、真实标题选中、进程重启持久化；同源冲突取消与删除取消保持完整index／score元数据；确认删除并再次重启无残留 | 两输入的App删除后外部字节仍相同；正式Picker恢复Satie，原90字节index逐字恢复，scores／transactions为空，未写回旧index |
| F10两比例定位／时钟 | 32%与100%均实际非零拖动→播放推进→暂停两次观察冻结→恢复推进→再暂停；32%／100%指舞台比例，不是slider归一百分比 | 同PID实际链；不是仅设置状态或仅播放命令成功 |
| 必要语义视角 | 整体舞台、双手、高位俯视、脚与踏板组件的静态语义已读图；原PNG保留，小JPEG只用于语义查看 | 踏面有脚部遮挡；不称动态接触、完整连续录像或动作质量通过 |
| Scene及最终关闭 | 同PID初始曲库781／286bounds→已准备舞台784／288→最终曲库781／286；三纸面节点新增后清除，777共同实体身份、最终变换／bounds与原曲库一致，五个stage／piano／Rain实体ID三态相同 | 四宿主空wrapper更换及真实父挂点变化单列；不把不同准备时点、比例、运行UUID或姿态宽泛归一 |
| 交还／恢复／工具释放 | 相机交还、回到32%、最终关闭回曲库、无clock、真实曲库与存储恢复；scene debugger detach及新资产remaining空 | 两个先前unclaimed资产仍按原metadata保留，没有越权清理或将未识别资产说成已删除 |

原64MiB工具capture失败明确为NSData约93MB超工具上限；隔离v0.4.0容量候选只将上限及文案调至128MiB，pointer／zero／完整读取／detach／ownership检查不变。
仅对既定舞台与关闭后场景作有目的捕获，安装CLI与App均未改。
Roamer getPose同步XPC阻塞、系统vhmdd crash、一次advertised reboot、未终态旧receipt、问号guard前置失败及后续实际成功分别保留，未把工具故障虚构成产品回归或成功。
原生验收解决了P1预留的迁移门；不回改P1当时Deferred与失败历史。

## 2026-12-14 交付后消费者复验

F-90、F-92 修复后的独立公开消费者实际从仅有 MusicXML、ZIPFoundation 与四份未改公开测试文件的隔离 package 构建运行，32 定义 exit 0；未借用 HappyPianistCore、MusicCore 或专业求解器。MusicXML 完整 216 定义、Core 两配置准备各 155 定义通过。真实 PerformanceExport Release 构建 exit 0；`test_recital_plan.py` 42 项（含继承的基础合同）、基础 `test_contracts.py` 28 项单独重跑、stage selection 7 项分别 exit 0。五曲通过同一实际原生 exporter 重建，1951 逻辑／1951 物理音符，15 JSON 中 11 份逐字节相同、4 份仅 `source.handAllocation.plannerSourceSHA256` 不同；所有原 Resources/Music 文件 SHA 与路径集合保持不变。未将旧指纹写回新输出，也未用新证据冒称原已删除的 43 oracle／248 guard 逐项原始回执已恢复。原件在 `research/post-delivery-review/`，见 `continue-public-consumer`、`continue-export-build`、`continue-test_*`、`continue-corpus`、`corpus-comparison.json` 和各自 `.exit`。

## 发现项与关闭条件

## 发现 F-93

- 任务：`P2-T4`
- 严重级别：`High`
- 状态：`Resolved`
- 位置：`Packages/HappyPianistCore/Sources/Library/SongLibraryImportTransactionService.swift:286-318`
- 摘要：`导入只校验复制前的源文件，实际暂存内容未校验`
- 风险：`外部曲谱在复制期间发生变化时，可能暂存不符合原格式边界的文件并进入提交队列`
- 预期修复：`保留源文件预检，将重复校验改为同卷暂存实际文件的权威校验，校验成功后才同步、指纹与登记`
- 验证：`正常 MXL 与复制时内容变化的 MXL 确定性测试；真实暂存、索引和事务清理断言；Core Debug/Release 回归`
- 解决证据：`90303f2b；真实暂存复制期间 MXL 变化的确定性 Red 1 issue、修复后两个参数实例 Green；macOS LibraryTests Debug/Release 各40定义通过；最终 AVP Host 曲库53项通过，另有1条已证为重构前存在的 golden 失败；真实文件选择器同名替换保持原曲目 ID、其他曲目、选择及列表位置，版本更新，SHA256 匹配，无残留事务。原件 research/post-delivery-continuation-20261214/。基线 Core 全量两配置各404定义通过，最终仅重跑受影响套件，不冒称405全量。`


## 发现 F-92

- 任务：`P2-T4`
- 严重级别：`High`
- 状态：`Resolved`
- 位置：`Packages/HappyPianistCore/Sources/ScorePreparation/ScorePreparationService.swift:124`
- 摘要：`独立 SDK 的合法非规范时基被准备层直接解释为 3840 ticks/quarter`
- 风险：`书写位置及实际演奏计划可错时，输入 480/960 时基仍宣称规范时基，造成音符时值失真。`
- 预期修复：`准备层统一要求产品规范时基，移除未被使用的 parser/structureExpander 注入及唯一实现的 parser protocol；独立 SDK 仍支持调用者选择时基。`
- 验证：`timebase-red.exit=1；两个合法独立 SDK 时基，书写、written/performed 三种入口共 6 项应拒未拒的断言失败；规范时基对照通过。复跑准备和独立 SDK 套件。`
- 解决证据：`原版 timebase-red.exit=1（480/960 两实例各三入口共6 issues）。修后规范时基对照与异时基三入口精确错误通过，Debug/Release ScorePreparationTests 各155定义全部通过；独立 MusicXML 216定义 exit0，保留 SDK 自定时基、文件安全策略和取消能力。唯一实现的 MusicXMLParserProtocol 和从未使用的准备层注入移除，无兼容转发；实际准备服务协议仍有 Host 替身，保留。原件 research/post-delivery-review/。`


## 发现 F-90

- 任务：`P2-T4`
- 严重级别：`High`
- 状态：`Resolved`
- 位置：`Packages/HappyPianistCore/Sources/ScorePreparation/ScorePerformancePreparation.swift:50`
- 摘要：`书写准备与实际演奏计划缺少同源事实绑定`
- 风险：`合法的不同源演奏计划可与原书写谱面组合，独立调用者可得到声谱不一致的 PreparedScorePerformance。`
- 预期修复：`在已有 project 边界核对同源身份与专业规划必须保持的中立事实；不限制合法物理规划结果。`
- 验证：`projectionRejectsPerformanceFromAnotherSource 原版实际执行 1 项失败，退出 1；增加同源事实差异反例，复跑合法演奏及完整受影响套件。`
- 解决证据：`同版本原实现专项 1 项 1 issue，exit 1（projection-source-red.log）；修复后同源与异源事实反例通过，ScorePreparationTests 154 项全部通过，实际专业规划测试 r1JointPreparationSelectsPerformanceFactsWithoutRewritingTheScore 通过。core-green.log 另有独立纸面渲染 Red，已列 P5 F-91；全量 exit 1 不冒称全绿。修复未改事实生成、物理规划、公开类型或记谱输出。原件：research/post-delivery-review/。`


### P2-F01 · Low · 研究说明仍停留在提交前状态

- **状态**：Resolved。原owner已完成三处当前状态修正；本审计随后直接读回实际正文，核到真实提交SHA、264路径、T4已核销及唯一正式审计引用。
- **位置**：`research/p2-preparation/README.md` 的“C：静态准备与真实演奏装配”标题、“最终访问级别增量”尾段及“当前交付”段。
- **原因与可达影响**：C已实际提交、T4已completed，但标题仍写“验收中”，最终增量与当前交付仍写“等待独立终审／未暂存或提交／尚未核销P2-T4”。读者会误判当前交付状态；生产、测试和原始回执不受影响。
- **最小修正**：由原owner只同步这三处当前状态，链接真实commit-c-receipt及本审计；保留旧失败、预冻结身份和所有验证范围，不预写阶段Go。
- **核验**：更正后的README SHA256为 `02d72eca84d52e5b2dcae201373b08215b4fcec826af8cd8beb93d47a842787b`；commit-c-receipt与audit-p2链接存在且解析正确。当前HEAD与Todo SHA未变；没有重跑产品或把三词收尾前证据改称提交后实跑。

既有C-IR-01（数据流职责说明）与C-IR-02（三个内部helper过度公开）均已有实际修正和独立读回，前者仅文字，后者精确21字节并有真实消费者增量。
B的API输入域说明Low已以仅注释增量关闭。
T1 B1成本与B2迁移非回归已按当时原件有界核销，不把保留的严格Paper失败改标Resolved。
本轮没有新建产品缺陷finding，也不把未知根因、历史失败或未到期P3/P4工作误记为P2漏交。

## 适用条件、保留失败与未验边界

P2已识别且可安全执行的格式、输入、取消、坏值、事务、恢复、公开能力及编译闭包，已按上述独立矩阵、完整包、真实消费者和原生后效核销。
原输入限额／压缩安全／Unicode、格式和产品错误优先级、结构模式与fallback、手别／范围／速度／循环／复奏／踏板、坏physical／planning／config／provenance、冷加载／复用／迟到取消均有对应原始入口。
不将完整测试套件等同所有现实条件穷尽；以下逐项保留范围、影响与接续方式。

| 未验或保留项 | 具体原因、已知影响与替代证据 | 补验／归属及是否阻塞P2 |
| --- | --- | --- |
| 原严格纸面Red／旧Golden | T1正式202仍为201 pass／1 fail／2 issues；两份原失败图未保存，内部非确定性根因未知。公平同输入P1原件已有两类medium baseline，当前异常命中旧类、六sample逐字相同；当前202通过不抵销旧Red | 现行plan已明确有界迁移非回归依据；不阻塞本次职责迁移。新字体／几何／原图差异须按影响补验，P5完整整合门仍执行；不预热、放宽像素或改golden |
| 原完整Host的失败／跳过及最终全Host未重跑 | P1原完整449 pass／4 fail／6 skip、T1后450 pass／2 fail／7 skip分别保留；定向修正、当前39／98和独立五曲是不同运行。没有把计数拼成一次全绿 | 当前受影响模块已有实际回归及身份／影响证明；无新可达缺陷，按plan不机械重跑未变部分。P5仍执行整合验收，已知Golden／显式probe／暂停研究各保留归属 |
| MIDIIO两个虚拟端点 | 原权限不允许建立端点，真实23定义只有21实跑通过；当前19项输入完全同源 | 不阻塞未改MIDIIO的P2边界迁移；获得适用权限后按原测试补验，不虚构23通过 |
| 真实Vision Pro | 当前没有获授权实体头显证据；Simulator不证明现实空间吸附、舒适度、真机帧时间或时延 | P2没有改动相关硬件／资源算法，已有当前27.2编译及Simulator交互；不阻塞P2，P4/P5或R1按实际设备补验 |
| 第二物理音频路由、主观听评、音画同步 | 现有Host／PCM／同版时钟不能替代真实路由切换、听觉质量或连续对齐；不得为取证修改用户全局音频配置 | 原P4资源所有权与R1正式演出门继续负责；本阶段不声称此能力完成 |
| 四视角动态接触／完整演出录像 | 当前四视角是静态语义，脚部部分遮挡；没有同版完整连续动作质量证据 | 不阻塞纯架构交付；R1正式验收必须用同版人物、钢琴、音乐和实际连续动作，不从图片或归档计划推断 |
| T22、La candeur／Op.100 No.1、notation83 | 原T22行为Red与未运行Green、notation83原Red和源身份保留；held-out只允许身份核对，没有新准备／规划／候选 | 明确继续暂停，不以P2 Go恢复。按Feature需求在架构完成后另经用户授权接续，不把专业算法修复并入本阶段 |
| 原SMF累计量化偏差 | P1已有逐事件delta取整偏差；本阶段精确保持音乐字段、顺序与编码结果，没有改成无损时间 | 现行合同下不阻塞迁移；新算法或编码语义改变须在原归属单独验证 |
| 性能相对P1的成本差 | 首projection历史样本更高、最后lifetime peak上升，跨窗口／后端差额不能精确归因；重复工作已有针对性清理和全字段验证 | 没有可达功能、限额或复杂度合同违约，不把尚未实施优化变成新前置；后续实际回归按同工作量补验 |
| 历史恢复及旧选择器 | P1六个退役资源原字节仍缺，旧完整App不能逐字复原；F11选择器等后续门保持，不恢复退役模块 | 不影响已冻结现行包／五曲／C链。P5按新target映射及原证据处理，保留历史未知 |
| 不同系统版本 | 当前原生契约只要求visionOS27.2／Xcode27.2；无旧runtime验收 | 旧系统不在适用环境内，不列为缺口、不安装或启动旧版，也不据此缩减其它条件 |

外部消费者、Host与原生的不同ZIP／SDK来源各按实际锁、checkout和binary记录，未为了测试升级依赖或改变冻结输入。
MCP会话过期不能补造原终态；原持续日志／回执、明确来源的后续转录与当前实际输出分别标注。
原wrapper、汇总器、观测工具和编译接线的失败均保留，错误路径的预期拒绝不算产品失败，启动／零测试exit0也不算通过。

## 文档与执行流交接

长期职责已同步到[architecture](../../../docs/architecture.md)、[data-flow](../../../docs/data-flow.md)、[storage](../../../docs/storage.md)及[testing](../../../docs/testing.md)，构建／配置仍由现有owner说明。
MusicXML独立能力、真实准备阶段、Library事务、静态闭包与消费者组合均与当前代码一致；无第二套长期状态或重新开放的兼容路线。
P3的PianoStage独立性、原生资产适配／研究target与后续共享运行时，P4的实际音频所有权和宿主功能目录，仍按各自计划实施；不是本阶段已经完成的能力。

**最终 Gate：Go。** P2-T1至T4均有真实实现、必要清理、实际消费者、适用验证和原子提交；本轮唯一Low已关闭。上述历史Red、跳过、未验及暂停边界继续有效，不因阶段Go自动核销。
本审计不提交Git、不改Todo、不启动P3；交回主执行流按原授权推进。

