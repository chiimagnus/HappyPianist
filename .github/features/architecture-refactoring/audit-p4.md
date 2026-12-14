# P4｜阶段审查

审查对象：[Feature 需求](idea.md)、[P4 实施计划](plan-p4.md)及当前源码、实际构建与原生回执。
实时任务状态以 `todo.toml` 为准；本页是本阶段唯一审计。

## 结论

**2026-12-14 交付后复审：No-Go。** 以 `b26ec7b8` 为原交付基线，独立追查 P4-T1 的停图恢复至双端真实视图，发现 F-02。修复 `9cfdfc17` 已通过双端 Debug 构建、依赖门禁（11 package／36 target）、visionOS 27.2 两个定向 Host 测试及完整归档／音频两套件（45 定义／117 实例，零失败、零跳过）。首次选择器误匹配零测试不计为通过。原生真实路由变化后的控件交互和最终 Release／硬件条件尚未重新核销，F-02 保留 Open；已注入真实通知处理路径但不是实际设备断开。原件见 [本轮回执](research/post-delivery-p4-recovery/recital-regression-summary.json)、[定向回执](research/post-delivery-p4-recovery/recovery-summary.json)。测试记录有 QoS 反转告警，未证明用户性能退化或已经修复。以下 Go 只保留原历史阶段结论。

**Go（保留下述已明确的能力边界）。** P4-T1 音频所有权修复和 P4-T3 宿主功能归位均已完成；
实际根因验证、双端构建、受影响 Host、原生操作及用户状态／资源恢复已按适用身份独立核销。
F-01 已关闭，没有未解决的阶段阻塞项。
T3 两笔实际提交、Todo 绑定和 `phase-complete` 原始终态均已核对；当前 HEAD 为
`287be0874f3842908825aa5857de07bd05c12c82`，index 与工作区清洁。
Mac 当前 Debug／Release 全部成员逐字同 T1，按主审接受的身份依据复用 T1 原生实测。

可以进入 P5。最终两端 Release 默认用户链、同输入性能／内存及尚未归类的严格栅格条件仍按 P5 处理；
本结论不把这些后续门计作已验，也不表示整个架构 Feature 已完成。

### 审查分工与独立性

本页由 `p3_session_owner` 汇总：它是 T1 的实现者，因此不将本页称为 T1 的全新源码盲审。
T1 的实际播放器／测试、SDK 合同与修复差异由 `p3_native_owner` 在本会话独立逐项读取，
根代理另核生产 Red／Green、HAL、Host、构建及源码；这些源码审查主要留在会话消息和 CodeGraph 原始读回。
独立原生和数字结果有[正式报告](research/p4-audio/native-01/README.md)、
[数字独审](research/p4-audio/native-01/digital-alignment-independent-review-02.json)及
[最终身份回执](research/p4-audio/native-01/independent-review-final-01.json)。
该最终回执只封存报告身份，不能扩写成一次新的源码盲审。

T3 由 `p3_native_owner` 实施，本页作者独立核对实际 Git 内容、十份源字节、CodeGraph、
工程／路径消费者、checker 与 fixture、原始编译列表及磁盘产物。
根代理并行读取关键原件。额外审查代理在加载 AGENTS 前因执行环境 HTTP 502 未能启动，
本轮沿两名既有代理交叉审查，没有外部会话绕过，也不宣称整个 P4 经过新代理盲审。

## 任务与改动

### P4-T1 · 已提交的音频所有权修复

功能提交为 `0416e3143bf49f1d1d522a7cd93a18687415b745`；
Todo 绑定提交为 `610b3b6109e8be6b13bc9906d43e86a432a8dacc`。
实际六路径改动及提交回执集中在[音频验证](research/p4-audio/verification-01.md)，
本页不复制探针、媒体或完整文件哈希表。

当前 `RecitalAudioPlayer` 仍使用既有串行执行器、单 CAF 和实际源样本时钟。
真实图停止、render time 失效后保留最后有效样本／呈现时间对；
播放中 seek 只更换调度片段代次，图通知仍绑定真实 engine。
停止触发的完成回调与自然 EOF 分开，未增加依赖尾回调时 sample 必达末尾的围栏。
通知回到 owner 后核实际图身份，媒体重置的异步路径保留取消检查。

AVP 唯一播放器在激活成功后拥有会话，停止 I/O／释放图后显式停用，并保留停用错误。
独审发现的 close 清掉新停用错误问题已按实际顺序纠正。
27.2 使用真实 inactive Context 单路径，未构造系统 Context、保留废弃监听或添加空恢复监听。
删除无消费者 `PianoSamplerGraph.live()` 与仅剩单调用的旧包装；
离线 renderer 的取消、停止与不完整文件清理合同保留。

### P4-T3 · 已提交的原样迁移

功能提交 `3b5db8994dddfca0c00e508143451e5ce8b44e5b` 包含 14 个变更记录（29+/2−），
与已审候选 diff 逐字相同。metadata 提交 `287be0874f3842908825aa5857de07bd05c12c82`
只含本 Feature 的 Todo 绑定与暂停记谱计划的一行当前路径修正。
迁移前审查基点是 `610b3b6109e8be6b13bc9906d43e86a432a8dacc`。
[候选](research/p4-host-organization/candidate-01.json) SHA 为
`4cef8076a1e587c07877a7f6643a9b9e8792c39136be49b35fe2331ef33c297f`，
[实际 diff](research/p4-host-organization/candidate-01.diff) 为
`32af82314e12856833aada9b876d54e3315d2dc3654edaec13e69c0f7d88efae`；
691 项源身份为 `7821159a647309eb27a13f94d2fa0475747f02b254d1f5b686ab03dc208636f7`。

独立比较迁移前 Git blob 与已提交新文件，十份 Swift 均逐字相同：
AVP 的 App 三份、Library 五份、Recital 两份分别归入对应功能目录；
Mac 三份继续根目录平铺。旧文件与路径链接不存在，四类横向分组和无用途空目录已移除。
两份旧目录 Finder 元数据在迁移时按 SHA 留痕，原生恢复后仅删除本轮副本与空目录；
[清理回执](research/p4-host-organization/retired-metadata-cleanup-01.json)确认宿主根部原元数据未变，原 move 回执仍在。

工程继续使用原文件系统同步组，未新增 target、package 或宿主互引。
AVP／Mac 分别编译自己的宿主源和同一 24 份 Shared 源。
新增 App 源目录不改变独立的 `Resources/App` 同步组和 Info.plist 例外；
实际 AVP bundle 顶层 Info.plist 只有一份，没有误打包 `App/Info.plist`。
Tools 当前路径消费者未留下十份旧路径；测试文档保留的旧 Services 迁移句是历史说明。
`R1Stage.bundle/Models` 是资源路径，未被当作宿主旧 Models 分组删除。

同一 dependency checker 增加五行宿主目录约束；
既有 fixture 新增两个定义，覆盖两宿主 × 根／Library 内 × 四类目录的 16 个拒绝条件，
以及合法类型名、普通文件名和独立资源目录的正例。
没有改原断言或另建目录治理工具。
[架构](../../../docs/architecture.md#host-source-organization)和[测试说明](../../../docs/testing.md)同步真实归属，
不把文件夹表述为编译模块。

## 提交与阶段绑定

[功能提交原件](research/p4-host-organization/functional-commit-result-01.json)与
[metadata 原件](research/p4-host-organization/metadata-commit-result-01.json)实际 exit 0；
本页作者另以只读 Git 重算功能／metadata diff，分别匹配 `32af8231…`／`c05fa60f…`，并核父链和精确路径。
按 TOML 解析，P4-T1、P4-T3 均 completed 并分别绑定各自功能提交，其他任务对象未被 T3 改写，P5 仍 pending。
[阶段完成回执](research/p4-host-organization/native-01/phase-complete-p4-01.json)的 CID
`1cd6ccd2-4531-4474-a799-b2738cd37be3` 实际 exit 0，原 log 为 `PHASE COMPLETE`。
[最终状态](research/p4-host-organization/final-state-01.json)的 11 项检查全真，691 源身份仍为 `7821159a…`。
阶段工具结果只证明状态完整；本页 Go 同时依据前述独立功能、原生与恢复审查。

## 发现项

## 发现 F-02

- 任务：`P4-T1`
- 严重级别：`High`
- 状态：`Open`
- 位置：`HappyPianistAVP/Recital/RecitalWindowView.swift:116-145; Shared/Recital/RecitalSession.swift:409-413`
- 摘要：`音频中断后的可恢复提示遮蔽 AVP 播放控件，只能重载`
- 风险：`音频 actor 保留非零呈现位置，但用户无法直接续播；重试重新加载曲目并将位置归零，违反 P4-T1 显式恢复判据。Mac 同时提供会丢失当前位置的重试入口。`
- 预期修复：`复用会话现有 program、spatialError 与 errorMessage 区分需重载错误与可恢复播放提示；保持当前演出和播放控件，不新增播放状态或时钟。`
- 验证：`真实会话播放后注入现有路由通知，验证非零位置、同 program 身份、恢复提示不需重载、显式播放推进；保留归档错误重试覆盖，双端编译及原生 UI 补验。`
- 解决证据：`9cfdfc17`；[源码与测试差分](research/post-delivery-p4-recovery/candidate.diff)、[源 SHA](research/post-delivery-p4-recovery/sources.sha256)、[实际回归](research/post-delivery-p4-recovery/recital-regression-summary.json)。代码修复与 Host／构建验证通过，原生路由通知及界面操作补验未完成，不提前关闭。


原阶段审查时，没有尚未修复的已证源码阻塞。
F-01 原为必要验收缺口；现已依据实际 AVP 操作、四次场景交接及最终恢复关闭，不将其改写为已发现并修复的产品错误。

## 发现 F-01

- 任务：`P4-T3`
- 严重级别：`Medium`
- 状态：`Resolved`
- 位置：`plan-p4.md#p4-t3；research/p4-host-organization/native-01`
- 摘要：`新目录候选的 AVP 有限原生链与最终恢复尚未封口；Mac 按完整产物身份复用 T1`
- 风险：`构建和Host通过不能替代实际曲库、研究回放、窗口交接及用户数据恢复；现阶段不能给P4 Go。`
- 预期修复：`沿已批准的有限原生计划完成 AVP 真实入口和 owned 资源恢复；Mac 复用 T1，保持当前源码冻结。`
- 验证：`核实际PNG/AX或其失败边界、PID/场景与CAF释放、源/产品及原用户文件后核，再更新本审计。`
- 解决证据：`research/p4-host-organization/native-01/README.md、result-01.json 和 after-01.json：18 次同 PID 93341 观察、四次目标先 active 后源 disconnect；实际模式切换/播放暂停/返库重进可见，正常返库后两份 lsof 无 CAF、新 tmp 为空，17 恢复门通过。定向 SIGTERM 仅为测试清理，其 exit1 与后续无 PID 读回保留；AX error3 和默认位置边界保留。`

## 验证与未覆盖

### T1 · 根因、实际输出与复用依据

| 条件 | 实际结果与边界 |
| --- | --- |
| SDK 完成顺序 | 自然完成回到 owner 时 engine/player 为 true；真实 engine.stop 后 time 为 nil、player 仍 true，1 秒窗没有 completion。不能把该臂写成“stop 已触发 EOF”。 |
| 生产真实停图 | 原两臂从 5.358208 秒退回 5.125 秒；额外真实 node.stop 臂误报 12 秒 EOF。相同探针修后 18/18，合成配置通知仍单列，未冒充 HAL。 |
| 实际 HAL | 48k→44.1k 先停图并发真实通知的 Red 已复现；修后 12/12，仍 44.1k 时以新 engine 恢复 48k 源并推进，最终实际恢复 48k。 |
| Host 行为 | Audio 12 定义／23 实例、Calibration 2／2、Corpus 1／5、Archive 32／93：合计 47／123，0 失败、0 跳过。原 EOF、seek/range、错误恢复、同图 seek 后停图等语义保留。 |
| 原生双进程 | Sim 与 Mac 各有真实 PID／播放状态；交错暂停、恢复和关闭不停止另一端，均到自然 EOF；三个新 CAF 正常释放，最终 24 恢复门通过。 |
| 持键与踏板续播 | 同一源 PCM、原模板和四确认窗；完整原域搜索纠正周期波形局部峰，四窗相关均 ≥0.999747。首窗包含真实持键与 CC64 尾音的重叠区间，不称整窗持续持键。 |
| 长播数字证据 | 预先固定两个校准窗拟合单一时基，再验证原六留出窗和原尾窗；六窗均 ≥0.999741，非静音尾窗 0.995193。未逐窗调参、改变阈值、处理生产 PCM 或修改时钟。 |

原始 Red、SDK 编译失败、零测试回执、数值低相关和修正过程均保留在
[验证总回执](research/p4-audio/verification-01.md)与[独立原生报告](research/p4-audio/native-01/README.md)。
当前 T3 十份 Swift 只改路径，T1 四份实现／测试文件、Shared、资源和研究输入保持同版；
T1 的上述实测可以按身份复用，目录迁移不要求重跑音频探针或再次改变 HAL。

### T3 · 实际自动验收

| 入口 | 实际结果 | 原件 |
| --- | --- | --- |
| 原 checker＋新增目录反例 | exit 1；一个定义的 16 子条件全部实际错误放行，形成明确 Red | [原日志](research/p4-host-organization/dependency-layer-red-01.log) |
| 修后完整 fixture | exit 0；59 个定义，含原 57 与新增 2；16 拒绝子条件保留 | [日志](research/p4-host-organization/dependency-fixtures-01.log)、[终态](research/p4-host-organization/dependency-fixtures-01.terminal.json) |
| 实际仓库依赖门 | exit 0；11 packages／36 targets，不把最小 fixture 的 target 数混为真实仓库 | [日志](research/p4-host-organization/dependency-real-01.log)、[终态](research/p4-host-organization/dependency-real-01.terminal.json) |
| AVP Debug BFT | exit 0／16.799s；35 源、122 bundle 成员 | [构建](research/p4-host-organization/avp-debug-bft-01.json)、[产物](research/p4-host-organization/avp-products-01.json) |
| Mac Debug | exit 0／14.383s；27 源、55 成员 | [构建](research/p4-host-organization/mac-debug-build-01.json)、[产物](research/p4-host-organization/mac-debug-products-01.json) |
| Mac Release | exit 0／108.773s；27 源、39 成员 | [构建](research/p4-host-organization/mac-release-build-01.json)、[产物](research/p4-host-organization/mac-release-products-01.json) |
| AVP Release | exit 0／22.056s；35 源、41 成员 | [构建](research/p4-host-organization/avp-release-build-01.json)、[产物](research/p4-host-organization/avp-release-products-01.json) |
| Archive | exit 0／13.201s；32 定义／93 实例、0 fail／skip | [回执](research/p4-host-organization/archive-tests-01.json)、[xcresult 摘要](research/p4-host-organization/archive-tests-summary-01.json) |
| Stage／Layout | exit 0／43.012s；9 定义／9 实例、0 fail／skip | [回执](research/p4-host-organization/stage-layout-tests-01.json)、[xcresult 摘要](research/p4-host-organization/stage-layout-tests-summary-01.json) |

本页作者独立读取实际 SwiftFileList、LinkFileList、原始 nm 和磁盘成员：
四配置源数量均唯一，经十路径映射后源字节集合与 T1 一致；
AVP Host 的 80 份源码也原样保留。
Mac 两配置所有成员逐字同 T1；AVP Debug 仅 App dylib、Release 仅 App 可执行文件变化。
全部非二进制内容和当前配置／资源均保持，不需要 lighting 语义补偿。

Debug 为实际 `-Onone`／DEBUG，Release 为实际 `-O`／无 DEBUG。
两端 Release 各有五项声明 stage 资源加一份配置，无研究轨道、Host、Roamer 或测试包。
AVP 原 nm 的 30 条研究文件名命中逐条对应既有源／对象元数据或共用 Release 函数计数，
Mac 为零；外部研究／测试 owner 符号均为零。
正式 PianoPerformance／DAQP 依赖继续按原真实合同判断，不因名称误判泄漏。
每份构建／Host 回执均为真实终态，记录输入前后相同与 owned 进程组为空；未因 MCP 终态 TTL 到期重跑构建。

### T3 · 有限原生与最终恢复

[原生报告](research/p4-host-organization/native-01/README.md)和[原始索引](research/p4-host-organization/native-01/result-01.json)
保存 45 条命令、18 次同 PID 93341 观察。本页作者亲看仅音乐暂停 0:55、切回研究仍暂停 0:55、
研究播放 1:01／暂停 1:29、完整 Library/Rain/欣赏入口和重进 0:00 准备态；人物、钢琴及谱纸可见。
两条最初读图传输失败不改写为图像事实；本页最后一张 final-library 原图读取亦遇 Transport closed，
末次返库的 scene 状态及释放由已保存日志和终止前资源回执核对，最终 PNG 仍按原件保留。
全部 AX 为 error 3；截图整秒读数不是精确样本时刻，也不宣称截图与 AX 原子采样。

完整 PID 日志中的四次交接都先使目标 scene active，再 disconnect 来源；以下为 2026-12-14 本机 UTC+8 时间：

| 交接 | 目标已 active | 来源 disconnect |
| --- | --- | --- |
| 初始 Library → Volume | 07:07:42.406 | 07:07:42.703 |
| Volume → Library | 07:18:59.562 | 07:18:59.813 |
| Library → 新 Volume | 07:21:33.793 | 07:21:34.041 |
| 新 Volume → Library | 07:24:27.494 | 07:24:27.725 |

两次 App 自有 X 返库后的实际 lsof 均无 CAF 句柄，新增 tmp 为空；历史四 CAF／三 reality 内容保留。
这些发生在测试结束的定向 SIGTERM 之前，证明 App 内正常返库释放。
SIGTERM 只恢复初始无 App 进程状态；首次轮询字符串变化令收集器 exit 1，独立只读 ps 已无该 PID，未再次发信号。
原异常及[解释回执](research/p4-host-organization/native-01/owned-app-cleanup-resolution-01.json)保留，不称自然退出或系统关闭验收。
[最终 after](research/p4-host-organization/native-01/after-01.json)实际 CID `bdb6ca60-e128-46b8-8e07-cc6987d288b6` exit 0，17 门全真。

本轮重进默认位置偏上，仅转向取景后控件可达；不将其称为默认 placement 修复。
原日志仍有 3 条 31-buffer 上限错误、9 条 SpatialAudioServices XPC、2 条 association -10879 及其他系统告警，
不以可见画面宣称全部 shader／音质通过。当前仅核销目录迁移受影响的有限链，不重复 P3 竞态或 T1 音频专项。
Mac 两配置全部成员同 T1，按身份复用其实际交互／恢复；本轮未重新启动 Mac。

### 已接受的能力边界与后续条件

| 条件 | 真实限制、替代证据与后续 |
| --- | --- |
| 27.2 新会话通知送达 | SDK-only 01c 的主队列回执到达，sync/async 真激活／停用均成功，但各 3 秒窗 raw active/inactive 为零。当前只核销实际停图、清图、停用无错和显式恢复；真实 system Context 送达未验，应在实际可用平台补验，不伪造 Context 或称 SDK 根因已证实。 |
| 已排队旧回调／异常恢复分支 | 旧图移除订阅后再 post 只证明订阅清理；实际 engine 身份与取消检查经独立源码审查。未声称强制复现每种已排队通知或 HAL 恢复异常；正常真实恢复与外部第三值不覆盖的守卫边界分别记录。 |
| 第二物理输出与声学听评 | 当前没有第二物理输出证据；Mac＋Simulator 双进程和一台设备真实采样率切换已验。Roamer WAV 是 13 个 Simulator 源的混合，不包含 Mac 音轨，不能冒充两路物理录音。可用设备和专业听评仍需按实际条件补验。 |
| 长录音与日志 | 两次 tap 之间有 0.704021584 秒未录区间；Roamer 无逐块时戳／丢帧计数，不能宣称连续 235 秒绝无异常。AVP 17 条 SAS XPC、4 条 association 错误仍存；已保存日志无 overload 等命中不是系统全绿证明。 |
| 专业动作、记谱与真机 | 保留 P3 原始纸谱失败及匹配控制的范围，不因 P4 构建通过改写归因。T22、La candeur 新研发、notation83 继续暂停；本阶段不交付完整专业演奏或真机质量。 |

上述 T1 限制已经独立复核并由根代理接受为当前实际环境下的有界交付条件，
不能在后续文档中删去；它们没有被当作已修复或全面 Green。
F-01、T3 最终提交和状态绑定均已闭合；上述已接受的能力边界继续随原始证据保留。

## 下一阶段的现行入口核对

P5 继续处理已定位的脚本证据遗漏：
`test-roamer.sh` 的 notation 请求含不在 Roamer 编译分支中的普通 UI 方法，
working diff 漏 Shared，且 standalone 回执未封存实际编译源／产品身份。
两个工程文件已经包含在现有 working diff，不能误报缺失。
这些问题不否定 P3／P4 另行封存的完整源与产品身份，也不在本次冻结候选中偷改。

P5 测试入口须保留 Hand-thesia 现成七项 fixture、Blender／USD 三项钢琴资产测试和独立 PianoStage 消费者。
MIDIIO 两个虚拟端点方法有真实权限门，既有 21 实跑＋2 跳过不能写成 23 实跑。
记谱计划的过渡依赖／PracticeTests 当前说明及 R1 T22 的接续首步留到 P5 按真实新路径更新，
历史审计、原候选／Red 和两 Feature 任务状态不改写。

P5-T2 另有明确配置条件：本轮实际原生是 Debug 研究配置，两端 Release 目前只有构建／成员／链接证据；
须运行最终默认静态／仅音乐的有限真实播放与关闭链，不能把 Debug 实测冒算为 Release。
同输入性能沿既有 1k／10k 冻结输入与原探针做匹配控制；保留 parse／selection、完整 projection 及 lifetime peak 的范围差别，
当前完整 projection 必含 written 和 association 两次真实调用。旧帧时间证据不足、跨窗口内存差异不能写成已无退化。
严格栅格中四组 lyric 已有迁移前同触发匹配；额外 current glissando/timewise、current slur/timewise、P1 wavyLine/partwise
仍未归类，不能因同名或局部匹配一概归为历史或 SDK 根因。

