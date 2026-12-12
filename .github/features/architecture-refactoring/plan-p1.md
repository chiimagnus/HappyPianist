# P1 · 冻结行为、明确职责与实际依赖

阶段结果：得到同一版本可复验的行为基线和按真实消费者确定的迁移边界，能够逐任务重构并判断是否退化，而不是在修改后重新定义正确性。

## 方案与依据

起始调查基于 `2fc815f7`。已有 `Shared/Recital` 和 `Shared/Audio`，两个 App 直接编译 Shared，不再从对方宿主目录挑选源码；不重复迁移这部分成果。现有 `Tools/Build/check-spm-dependencies.py` 检查曾通过 10 packages / 32 targets，同时报告 MusicXML → MusicCore 过渡边；无环不代表职责已独立。
本轮执行基线 `a23fd613` 已退役旧产品及诊断模块，实际门禁为 10 packages / 30 targets；以 [本轮编译图](research/p1-boundaries/compile-graph.json) 核对当前边界，不将历史 target 数量恢复为目标。
归档版本的 `HappyPianistCore/Sources/Practice` 曾包含 118 个 Swift 文件约 2.88 万行。退役专属业务后仍保留共同音乐能力；`RecitalArchiveLoader` 和 `Tools/PerformanceExport` 通过 `PracticePreparationService` 取得 `PreparedPractice`，独立欣赏和导出仍消费旧命名的准备结果，须解除数据投影和模块耦合。
`RecitalNativeMotionGeneration` 位于 AVP Services；共享钢琴 `GrandPiano` 位于 Shared/Recital/Stage；音频采样图已共享，退役后只剩欣赏的进程音频会话写入。
长期边界沿用 [architecture.md](../../../docs/architecture.md#target-architecture)，按 P2–P4 的真实输入输出收敛 R1 与共用能力的实际 target。宿主四类横向目录在 P4 按功能归位；不再迁移已退役业务。

<a id="p1-t1"></a>
### P1-T1 · 冻结现有功能行为与两条暂停研发现场

从当前 Git HEAD、两个 Feature 的 Todo 与实际回执开始；确认未修改的工作树、活动构建/测试、可用隔离构建位置、27.2 SDK、设备与真实资源，不占用其它工作。
核对 [R1 暂停候选](../r1-recital-performer/research/2026-12-12/native-rain-generation/pair-reference-anchor/paused-candidate/manifest.json) 和记谱第 83 批 [回执](../piano-notation-engine/research/p1-reference/PitchGestures-progress-evidence.json) 的输入、文件、SHA、失败和下一步；不运行其未获授权的研发实验、不覆盖或删除历史原件。
重构中修改到候选对应源码时记录旧→新符号/target/路径、验证脚本及测试入口，保留原始 diff 与 frozen-source 身份；在 P5 验证候选能在新布局下重新定位，必要时另存未执行的等价迁移 diff，不预先合入未验算法。第 83 批同理，不能把其原 Red 并入正式回归。
原 T22 外盘临时冻结目录现已不可用；恢复以原始 manifest、Feature 内归档及 [本轮逐 SHA 恢复映射](research/p1-freeze/recovery-map.json) 为准，不能沿用失效绝对路径直接运行旧脚本。
已匹配的 1151 份历史输入保持可追溯；其余 6 份为已退役人物与 AI 模型资产，不在当前消费者中恢复，也不将原 1157 份输入宣称全部复原。具体缺口、当前依赖核对及接续约束见 [冻结报告](research/p1-freeze/verification.md)。

复用记谱 P0 的五曲、40 组冻结指纹、萨蒂 24 区间及 P1 第 82 批完整源/语义/墨迹证据；基线若因之后真实功能提交变化，以当前真实版本重新记录差异，不能覆写历史 golden。复用 R1 当前完整归档、455 音萨蒂、四首公开基准与合法 Debug 私谱（仅本机）；冻结逻辑音符、书写 occurrence、物理击键 owner、时序/力度/踏板、指法与规划失败状态、序列 MIDI、派生归档身份、显示与动作采样。量测已有失败及无动作静态回放、Hand-thesia Debug 研究播放和独立求解单元，不要求 T22 短段成功。

纸面栅格按[迁移对照协议](../../../docs/testing.md#纸面栅格的迁移对照)固定新进程首次／后续身份、调用顺序和几何；已证有效 RGB 差异保留为迁移前 Red，原图及三进程复验见[纸面诊断](research/p1-raster-diagnosis/README.md)。Host 标准 Golden 保留同原二进制定向复验的稳定 Red，不改写历史值。
旧 KnownDeviationManifest 的 40 次失效引用按[原需求归属](research/p1-source-fixture/README.md)保留历史证据；P2-T1 即退役过时清单及其专用存在性测试，仍适用的真实语义断言由对应任务保留，不等 P5（P1 已完成任务的旧 Todo 回执仅记录当时安排，以本计划新归属为准）。不得为了清单路径存在恢复退役业务或把历史 planned 状态改称已覆盖。

依 [测试文档](../../../docs/testing.md) 建立同一版本的 package/Host/原生交互及离线生成基线；完整核对两个 App 的欣赏、曲库与存档读写、音频/舞台生命周期和真实日志；核对旧入口、资源、权限和运行依赖未进入 App。音频路由/冲突按 P4 所需先测；不能把既有故障归咎新架构，也不能无故将其排除。真机、受限网络或许可不可得则逐项记阻塞及替代证据。

交付：一次冻结输入、环境与可复验回执，必要原始证据放本 Feature research，不复制整个构建缓存或旧 Feature 的证据。确认实际测试执行数、退出码和最终结果。任何基线未建立的必要领域须在其迁移前补齐。
完整运行、终态及启动失败侧车由[唯一回执索引](research/p1-baseline/receipt-index.json)定位；[原 22 方法覆盖表](research/p1-baseline/ui-method-coverage.json)分别保留实际执行、最新结果、历史失败、未运行项和临时诊断，不累计成一次全绿。
真实用户曲谱导入／删除 UI 链尚缺基线，必须在首次实际改变该链依赖的格式校验、文件事务或宿主 Library 入口前（最迟 P2-T4），按[导入与删除判据](../../../docs/testing.md#用户曲库导入与删除)补齐；内置 Petzold 的无归档观察不替代真实导入项。当前替代证据仅为 Core Library 37 定义的事务／导入／恢复和 Host RecitalArchiveIntegration 26 定义的归档／请求／owner；Host NativeImport 20 定义属于人物几何，不能计入曲谱导入。回执与缺口见[行为基线](research/p1-baseline/baseline.md#用户曲库和删除入口的具体边界)。

Roamer 空间原 Red（拖动前像素候选为 0、结果包缺 Info）及语义取景缺口随[独立核验](research/p1-phase-audit/roamer-independent.json)保留，未到达的 Scene／SDK 操作不核销。Viewpoints 单项 XCTest 通过不等于四个命名视角均符合目标，fullStage 亦保留底缘裁切；notation 的跟随／关闭通过不证明整页可见。
[原生 Slider 单次回执](research/p1-baseline/ui-native-slider-probe-once.json)及[独立核验](research/p1-phase-audit/native-slider-independent.json)保留有效 xcresult 的 1 test／1 failure、make 2：唯一 `adjust(.6)` 在 `isHittable=true` 时因 Min／Max 端点均为 `(0,0)` 而事件合成失败。未到达实际 seek、after 附件及后续播放链，不计 Green，也不据此判定真实用户手势失败；XCTest 内部三次合成不是测试代码重试。
临时探针已按[恢复回执](research/p1-ui-fixture/spatial.slider-probe.restoration.json)移除，正式 UI 源逐字恢复 `aaa164a3`／`d003e135…` 与原 22 方法；原 Red、临时源及终态均保留。
必要语义取景、空间操作和原版真实非零 seek→暂停／继续／关闭恢复，必须在首次实际修改相关舞台／相机／谱面呈现、空间控件、定位入口或时钟绑定之前补齐，最迟在对应的 [P3-T1](plan-p3.md#p3-t1)／[P3-T3](plan-p3.md#p3-t3) 迁移前；按[取景与证据](../../../docs/testing.md#取景与证据)核对实际画面、输入效果及相机交还后的状态，单独探针不代替整条空间路径。

<a id="p1-t2"></a>
### P1-T2 · 建立全仓职责与依赖门禁基线

使用 CodeGraph 从 `LiveAppGraph`、`SongLibraryViewModel`、`PracticePreparationService`、`RecitalSession`、`MacRecitalView`、`prepareExportSource` 到实际 I/O 与派生结果；核对 `Package.swift`、`HappyPianist.xcodeproj/project.pbxproj`、Roamer 工程、Shared 编译成员、资源 installer、Python/离线工具与测试夹具。
按源模型、编解码、书写语义、演奏事实、计划生成、求解、平台绑定、呈现、业务会话、平台 I/O、资源与开发工具分类。逐项确定 R1 与共享能力的现有 owner、消费者、跨层依赖、共享状态与真实例外；尤其核对同一文件内混合职责。对宿主所有源码核对功能归位及编译/路径消费者；检查旧 Practice 共用类型的实际消费者，不保留仅服务退役业务的 API。将必须拆开的依赖闭环、公开类型、历史行为及不可删除的真实消费者落实到 P2–P4。

沿用 `Tools/Build/check-spm-dependencies.py` 与正反例测试，不另建第二套检查工具。确认现有检查能识别实际 target membership、传递依赖、生产/测试泄漏及明确过渡边；缺口安排随实际迁移收紧，冻结已通过基线。每个新增 target 的存在理由必须是独立职责且有真实调用方或独立使用验收；暂不能证明必要的不建空包。

交付：对照现有架构页修正与源码不符的现状描述；明确 P2–P4 的最小切割单元及依赖顺序，确定可原样迁移的代码、需解耦的类型、仅研究入口与产品路径。不得把模块盘点做成第二份长期架构文档或无期限调查。

## 阶段验收

两条暂停 Feature 的原证据及任务 ID 保持；同版源、环境、回执、测试入口与冻结数据可定位；已识别的环境、配置、异常、边界、实际消费者和不可测项有证据归属。确认后按阶段审计进入 P2。只读冻结和新增可重复验证夹具不等于实际架构已交付。
