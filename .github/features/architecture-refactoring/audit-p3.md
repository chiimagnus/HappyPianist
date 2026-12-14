# P3｜阶段审查

审查对象：[P3 实施计划](plan-p3.md)及[原始需求](idea.md)。
实时任务状态以 `todo.toml` 为准。审查基线为 `ed9451ec2e259035d4d406c98b63c76b0f48c549`，功能提交为其父提交 `2e9ea21709419947ac3640797d334f7983183f53`。

## 结论

2026-12-14 交付后复审：独立核对 `b26ec7b8` 的 14 个 Todo 提交绑定、原实施区间 51 笔提交的目的与变更范围，并追查现行 P3/P4 入口与资源所有者。F-04 已清理并验证；窗口身份和取消／资源交接防护存在实际消费者及回归依据，予以保留。大型历史迁移尚未逐行复验，原始冻结与完整原生证据也未全部重新核验，不签新的阶段 Go。下列结论保留原阶段签署时点。

### 2026-12-14 扩展复审（当前结论：No-Go）

原交付后的进一步审查沿实际 Library 窗口、App owner、恢复/选择、导入队列、索引与谱文件的所有权追查，发现三个可确定复现的 High 问题 F-05/F-06/F-07。分别由 `b1821839`、`84aadf5e` 根因修复：启动恢复由稳定 owner 持有，同名文件的删除和导入互斥，取消先等待当前事务结算并完成索引刷新，再释放修改所有权。原 Red 与最新 Green 见下方发现项和[扩展复审证据](research/post-delivery-wide-audit-20261214/README.md)。不改变其他并行审查者的工作或 Todo 原交付事实。

| 核验 | 实际结果与版本边界 |
| --- | --- |
| 独立包与工具 | `18402709` 六个包共 800 定义：798 通过、2 个权限相关 CoreMIDI skip；依赖正反例 59、stage/music installer 通过。旧 Core 402 定义，6 个严格像素 issues。并行审查 `6ba191b6` 后 Core Debug/Release 各 404 定义通过，证据及输入身份见 P5 复审；最终 `84aadf5e` 的 MusicXML 216、PianoNotation 148 两配置各实际通过。最终 Core 全量重复执行未结束，不记作通过。 |
| 曲库根因 | 初始 Red 3 测试/7 断言；删除同名真实文件竞态 Red 4 issues；取消交错 Red 3 断言。三个阶段 18、44、46 项组合 Green 不累加为独立测试覆盖数；最终 46 项通过。 |
| 双端最终构建 | `84aadf5e` 冻结 940 个 tracked blob、24 个 LFS 资产内容匹配，AVP Simulator 与 Mac Debug/Release 均成功；最终 Debug Host BFT 成功。 |
| 完整基线 Host | Swift Testing 原日志 453 定义，445 pass、1 fail、7 skip。MCP 30 分钟上限杀死收尾进程，xcresult 未封口，不将原始日志冒充完整结果包。 |
| 最终受影响 Host | `84aadf5e` 实际 xcresult 129 定义：128 pass、1 fail、0 skip；归档、音频、实际键位、空间、交接、尺寸、曲库及新增四个竞态相关用例通过。唯一失败为 `grandStaffNotationStandardImageRendererMatchesVisualGolden`，实际 SHA `6dfb4220…`、ink 1020，期望 `e4773857…`、ink 1000；在 `18402709`、修复中间版本及最终版一致。未定位视觉差异根因，不修改 golden。 |
| 原生用户链 | `b1821839` 候选（含 `6ba191b6`）普通 XCUITest 已完成 11 项、0 失败（原始日志，整批主动终止）；Roamer 单项快速重进 1/1，另 7 个未编入该 Roamer 构建的选择器不计数。真实自然结束、重播、返库换曲、快速关闭、重进复位、光柱、键位提示、无归档静态预览均实际通过。最终 `84aadf5e` Release 实际启动、曲库与 Rain/钢琴舞台加载，AX 可读；无可执行 AX Press，原始截图读取连接错误，未核销 Release 演出操作或文件选择器真实导入/删除。 |

**未核销：** 旧标准图 golden 根因及严格原生断言，最终完整 UI 套件、最终 Core 重复全量、真实文件选择器导入/删除、Mac 最终 Release 实际窗口/音路、物理 Vision Pro、CoreMIDI 虚拟端口权限、第二物理音频设备、全部极端组合及历史大型提交逐行核查。原断言和研究暂停状态保留，不发新的 Go。下列原阶段结论仅用于记录当时的交付事实。

### 2026-12-14 继续复审（当前结论：No-Go）

在 `679c9307` 重新执行 Core 完整 Debug、Release，各 404 定义通过；发现 P2-T4 的 F-93 后通过 `90303f2b` 修复实际暂存内容的校验边界。最终 LibraryTests 两配置各 40 定义通过，AVP Host 54 定义中 53 通过、1 条旧 golden 失败、0 skip；双端 Debug/Release 构建通过。完整 Core 404 的基线证据不冒称最终新增测试后的 405 定义全量。见 [继续复审原件](research/post-delivery-continuation-20261214/README.md) 及 P2 F-93。

- `679c9307` 的 7 项剩余普通 XCUITest 全部实际通过（独立 xcresult，0 fail/skip），与前次 11 项是不同的选择器、不同候选，不冒称同一最终提交的全套 UI。通过时钟推进/暂停/继续、重新播放、必要控制、演出退出后重新启动、乐谱跟随与关闭、换曲标题及尺寸恢复。
- 在专用 27.2 模拟器使用真实系统文件选择器三文件多选，实际写入谱文件/索引，3 份 SHA256 均匹配，事务目录为空。删除取消保持索引、文件和选择，舞台恢复；确认删除仅移除目标；重启索引和选择完全恢复。最终 `90303f2b` 对同名不同内容曲谱执行真实替换，保持曲目 ID、显示名称、列表位置、其他曲目和当前选择，版本 ID 更新，实际 SHA256 匹配，0 残留事务。Release 安装后再次实际启动，AX 显示已恢复 `Audit-Compressed`、`已加载 · Rain`。没有将 Release 启动当作 Release 完整演出操作。
- 在同一 visionOS 27.2 环境独立编译重构前 `a23fd613` 和 `679c9307` 的标准图测试消费者；保持原渲染调用和断言，两个均实际失败并捕获原始 800×320 RGBA。1,024,000 字节逐字节相同，SHA256 均为 `6dfb422082b06763d3eefe7b374683feac63efddef345b7c094af754736fe15b`。旧期望 `e4773857…` 未改，已证该夹具在此环境的失败不是架构重构引入，未定位更早的视觉差异来源，不扩大为全记谱输出等价。

仍未核销：物理 Vision Pro（设备清单未连接）、CoreMIDI 虚拟端口权限与第二物理音路、Mac 最终 Release 实际窗口/音路、同一最终提交全量 Host/UI 与 Core、完整空间视角/极端组合及历史大型提交逐行核查。损坏普通 XML 按既有导入边界可存储，打开仅见无匹配归档的静态预览，错误提示区分仍不足。本轮未修改其完整解析策略或专业动作研究暂停边界，不签新的 Go。

- **结果：Go，限 P3 架构阶段交付。** 钢琴组件、研究实现、共享欣赏会话及平台窗口的职责已实际分开；最终窗口身份、舞台交接和关闭恢复有真实用户可见结果。可交回执行流复核后进入 P4。
- **依据：** 独立核对计划、解析后的 Todo、提交内容、CodeGraph 调用链、原始测试结果与最终安装产物；旧证据按源码和触发条件复用，窗口变化由最终 11 版的两条原 UI 用例、原生交互及 11c 补验核销。没有发现最终候选新增且尚未解决的阶段阻塞。
- **结论边界：** 严格 Release 歌词断言仍有原始失败；Simulator Metal 限制、Mac 非 1 倍缩放复位、真机、第二音路及 R1 专业动作质量等边界继续保留。它们的已知事实、替代证据与后续条件见下文，不能据本结论宣称全部测试或全部渲染质量通过。

本次阶段审查独立于 T3 源码实施者；审查者参与了原生取证，主执行代理又直接查看关键原图、原日志及身份回执。此处不将两次阅读描述为两名操作者分别重跑原生验收。审计期间没有重建、重跑测试、操纵设备或修改产品源码，只新增本审计和有界只读回执。[独立身份复核](research/p3-session-boundary/system-reopen-02/audit-p3-final-state-read-01.log)、[最终产物与实际运行复核](research/p3-session-boundary/system-reopen-02/audit-p3-final-products-and-runs-01.log)

## 任务与改动

| 任务 | 实际交付与所有权 | 提交与核验 |
| --- | --- | --- |
| P3-T1 让钢琴与人物、欣赏独立装配 | `GrandPiano` 与真实键盘几何归 `Shared/PianoStage`；组件只持有 RealityKit 实体、88 键、69 个制音器、踏板和几何，不依赖 Recital 会话、Rain 或音乐事件。人物绑定和演出组合仍由原消费者负责，未复制琴键、资产或坐标合同。 | `cdd1abdc2c25be32a44fff93daf370bc24da7266`；[T1 独立审查](research/p3-piano-stage/independent-review.md)、[组件与工具当前身份复核](research/p3-session-boundary/system-reopen-02/audit-p3-component-reuse-check-01.log)。 |
| P3-T2 让人物生成与研究验证脱离正式播放 | 四份研究实现进入既有 AVP Host 测试 target；生产所需蒙皮捕获、可信绑定、姿态发布和采样仍留在共享运行链。没有新研究 App、target、路径桥接、轨迹生成或算法修改。 | `a8ed698985c05f337734f397d1ed67ad165c86bc`；[T2 最终独立审查](research/p3-research-boundary/final-independent-review-01.md)。四份当前文件逐字等于该提交；[当前复核](research/p3-session-boundary/system-reopen-02/audit-p3-component-reuse-check-01.log)。 |
| P3-T3 收敛双端欣赏会话与平台宿主边界 | AVP 请求与窗口协调归现有 `LiveAppGraph`；共享 `RecitalSession` 接受演出意图并持有一次 presentation 身份。Mac 保持自己的窗口、相机和交互。运行实体由现有 stage/runtime 持有；播放器提供实际样本时间。删除旧 `RecitalSession+Library`，没有平行会话、导航框架、第三窗口或新的计时器。 | `2e9ea21709419947ac3640797d334f7983183f53`，15 路径，693+/218−；[实际提交读取](research/p3-session-boundary/system-reopen-02/audit-p3-source-commit-read-01.log)、[最终窗口源码](research/p3-session-boundary/system-reopen-02/audit-p3-codegraph-final-windows-01.log)、[时钟与清理源码](research/p3-session-boundary/system-reopen-02/audit-p3-codegraph-clock-and-cleanup-01.log)。 |

T3 的关键合同已沿实际入口核对：选择先生成请求 UUID，再清理旧演出并打开对应值窗口；Recital 的 immutable UUID 不能重新认领全局新请求。接收窗口实际 active 后才关闭来源窗口；返库、失败和迟到事件都按所属 UUID 检查。旧窗口仅按旧值关闭，不能消费新请求。共同会话的异步 resolver、catalog、音频操作及 snapshot 保留代次、取消和 owner 检查；清理操作仍在取消判断前完成，旧任务不能写回新演出。UI/ECS 都读取实际音频样本时钟，没有另行积分的第二时钟。[窗口调用链](research/p3-session-boundary/system-reopen-02/audit-p3-codegraph-final-windows-01.log)、[异步与样本时钟](research/p3-session-boundary/system-reopen-02/audit-p3-codegraph-clock-and-cleanup-01.log)

正式 Library 仍是唯一普通窗口，Recital 使用绑定 UUID 的 volumetric `WindowGroup`，通过独立 open/dismiss 交接。跨 window style 的 push 候选实测失败后已撤除。为修复真实控件遮挡，最终将同一块 ornament 放到 `topFront`、以 `bottomBack` 对齐；控件、AX 标识、回调、宽度及原玻璃层保留。这是经授权的窄呈现位置修正，不能表述为所有改动都只有目录变化。[值窗口独立审查](research/p3-session-boundary/system-reopen-02/value-window05-independent-review-01.md)、[最终原生报告](research/p3-session-boundary/system-reopen-02/front-ornament-native-result-11.md)

元数据提交 `ed9451ec2e259035d4d406c98b63c76b0f48c549` 仅改 `plan-p4.md` 与 `todo.toml`（39+/15−）；独立解析前后 TOML，只变更 P3-T1、P3-T3 对象，T2 和其他任务对象未变。T1/T2/T3 均有真实提交，P4/P5 仍 pending，`current_task_id` 为空；`phase-complete`、随后 Todo validate 均实际 exit 0。其作用是记录状态，验收依据仍是源码及下列实证。[状态复核](research/p3-session-boundary/system-reopen-02/audit-p3-final-state-read-01.log)、[元数据差异复核](research/p3-session-boundary/system-reopen-02/audit-p3-raw-counts-and-baseline-01.log)、[阶段完成原日志](research/p3-session-boundary/system-reopen-02/p3-phase-complete-11.log)

## 发现项

## 发现 F-07

- 任务：`P3-T3`
- 严重级别：`High`
- 状态：`Resolved`
- 位置：`HappyPianistAVP/Library/SongLibraryViewModel.swift:215-375`
- 摘要：`取消导入在索引刷新结束前释放修改权，且可与正在提交的事务交错`
- 风险：`新导入先提交、旧回读后写回导致内存索引丢失；异步取消与同一事务提交可争用暂存和 journal`
- 预期修复：`由现有队列所有者持有唯一进行中的操作任务；取消先认领取消态、使旧代次停止推进并等待现有事务结算，再统一清理和刷新，完成后才开放修改权`
- 验证：`确定性暂停索引回读与导入提交，验证取消期间拒绝新修改、不并行取消、取消后新导入可正常提交及既有队列全量`
- 解决证据：`84aadf5e；取消期间迟到索引回读 3 条 Red；统一队列 owner 后 46 项独立 macOS 组合测试通过，包含提交中取消和重复取消。research/post-delivery-wide-audit-20261214/logs/library-cancel-red.log、library-cancel-owner-final.log、library-cancel-sources.sha256；原生最终组合验收单列。`


## 发现 F-06

- 任务：`P3-T3`
- 严重级别：`High`
- 状态：`Resolved`
- 位置：`HappyPianistAVP/Library/SongLibraryViewModel.swift:206-224,449-480`
- 摘要：`删除旧曲谱与同名导入缺少共同修改所有者`
- 风险：`旧删除在索引提交之后等待文件删除时，新导入可提交同名文件；迟到删除会删除新曲谱并留下损坏索引`
- 预期修复：`稳定曲库 owner 在完整删除操作期间排斥新的导入和删除，并让用户操作与该状态一致`
- 验证：`真实索引、真实导入事务、真实文件存储的确定性同名删除/导入交错 Red/Green；现有曲库和事务测试`
- 解决证据：`b1821839；实际磁盘、真实索引及导入事务确定性交错：原实现错误删除同名新文件，修复后 44 项组合测试、v2 AVP Host 53 项曲库相关用例通过。research/post-delivery-wide-audit-20261214/logs/library-delete-red.log、library-transaction-green.log、library-candidate-v2-host.summary.json；未以底层测试代替真实文件选择器删除链。`


## 发现 F-05

- 任务：`P3-T3`
- 严重级别：`High`
- 状态：`Resolved`
- 位置：`HappyPianistAVP/Library/SongLibraryViewModel.swift:60; HappyPianistAVP/Library/SongLibraryView.swift:186-194`
- 摘要：`曲库跨窗口存活但每次出现仍重新初始化`
- 风险：`快速返回会用磁盘旧选择覆盖尚未保存的用户选择；重复启动恢复可能争用活动导入；首次恢复失败被表现为空库且仍可导入`
- 预期修复：`由稳定曲库 owner 只完成一次成功的启动恢复，并合并并发启动；显式报告真实恢复错误，失败可重试；未就绪不能导入`
- 验证：`实际 Library 恢复服务和真实 ViewModel 的快速返库、并发加载、恢复失败再重试及导入门禁 Red/Green；完整曲库 Host 测试、双端构建与原生用户链`
- 解决证据：`b1821839；真实 bootstrap loader / app-owned ViewModel 3 个 Red、7 条失败断言，修复后 18 项通过；v2 AVP Host 53 项曲库相关用例通过，快速重进原生 1/1 通过。research/post-delivery-wide-audit-20261214/logs/library-bootstrap-{red,green}.log、library-candidate-v2-host.summary.json、native-ui-primary.summary.json；全量及文件选择器原生缺口仍见阶段复审。`


## 发现 F-04

- 任务：`P3-T3`
- 严重级别：`Low`
- 状态：`Resolved`
- 位置：`Shared/Recital/RecitalSession.swift:36`
- 摘要：`SpatialState.closing 从未被赋值或读取`
- 风险：`保留不可达状态误导双端关闭状态机`
- 预期修复：`删除 closing case；沿用同步 endPresentation 和真实异步清理`
- 验证：`全仓 Swift 引用核查；两端增量编译与既有窗口/资源关闭回归`
- 解决证据：`4ffe4827；全仓 Swift 无 closing 引用，删除后两端 Debug 增量构建（含 AVP Host 测试目标）exit 0；此前同路径的关闭、替换、归档与音频回归 45 定义/117 实例均通过；无可达状态变更。research/post-delivery-p4-recovery/cleanup-avp.exit、cleanup-mac.exit、cleanup-sources.sha256。`


最终基线没有新建 Open 的 High/Medium finding。执行过程中出现过的真实 Red 已保留，以下仅汇总其最终处置，不改写旧回执：

| 已证问题 | 最小修正与最终状态 | 证据 |
| --- | --- | --- |
| Library 经演出返回后，系统关闭再点 Home 图标可留下无可见窗口状态。 | 目标窗口实际 active 后才关闭来源。原两条同 PID Library 关闭/恢复序列已过；最终值窗口沿用该合同，Volume 关闭路径再由 11c 验证。 | [原生 01 原始结论](research/p3-session-boundary/native-01/README.md)、[active 交接序列](research/p3-session-boundary/system-reopen-02/native-result-01.md)、[11c 补验](research/p3-session-boundary/system-reopen-02/front-ornament-native-result-11c.md)。 |
| 快速重进后，旧 Recital 迟到退场可清除新演出并重新开 Library。 | 场景固定绑定请求 UUID，按值 open/dismiss；旧实例不能认领新请求。Host 身份保护、最终原快速重进用例及实际重进播放共同核销。 | [B 独立审查](research/p3-session-boundary/system-reopen-02/value-window05-independent-review-01.md)、[最终两 UI 原件](research/p3-session-boundary/system-reopen-02/front-ornament-ui-release-handoff-11.json)。 |
| bottom 系统 toolbar 遮住键面；topBack ornament 在正常返库重进后被琴盖遮住。 | 最终 topFront/bottomBack 单 ornament；同一原生眼位仅转向后，面板与琴盖分离。32%/100%、高度范围、弹窗及实际系统条均有图像和输入证据。 | [最终原生报告](research/p3-session-boundary/system-reopen-02/front-ornament-native-result-11.md)。09/10 原始 No-Go 仍保留。 |
| T1 初始 Release 编译在 Swift BorrowUtils 中失败。 | `1be08c12848755e1d8c4b9e22c6444ecff502558` 的局部 helper 改写解除编译失败，原语义与严格断言保留。后续两端及最终 AVP Release 实际成功。 | [T1 独立审查](research/p3-piano-stage/independent-review.md)、[最终 Release 边界](research/p3-session-boundary/system-reopen-02/front-ornament-release-boundary-11.json)。 |

Roamer getPose 卡住、AX error 3、XCTest 查询长度限制、坐标合成未关闭及误触系统共享入口，均保留为各自工具或输入事实；没有用命令 exit 0 代替系统关闭，也没有把精确进程清理当成功能通过。一次获准的专用模拟器重启只恢复输入服务，未核销当时尚未执行的关闭链。最终有效关闭证据来自新鲜原图上的真实系统 X 和场景生命周期。[原生 11/11c 报告](research/p3-session-boundary/system-reopen-02/front-ornament-native-result-11.md)、[11c 原始时间线](research/p3-session-boundary/system-reopen-02/front-ornament-native-timeline-11c.json)

## 验证与未覆盖

### 当前身份与复用范围

最终 691 项源码清单 SHA 为 `53ce4637ca5a6b971ee1d8fe56bb6734d900d242f8b060ea600bba19c6c8b933`。本次审计逐项读取实际文件，没有差异；另外核对正式 UI、文档及冻结研究输入。相对最初 T3 原生候选，593 项 Mac/Shared/Packages/Resources/Tools/Build 输入未变；相对最后一次 value-window-05 Host，691 项内仅 RecitalWindowView 改变。因此复用共同引擎、Mac、归档和 Host 身份断言，承载变化由最终两 UI 与原生 11/11c 补验。[源码逐项复核](research/p3-session-boundary/system-reopen-02/audit-p3-source-reuse-check-01.log)、[Host 复用边界](research/p3-session-boundary/system-reopen-02/audit-p3-evidence-reuse-read-01.log)

最终 Debug BFT 实际 exit 0（72.353s），35 个 App 源、1 个既有 UI 测试副本和 5 个 Roamer 源。Debug dylib 为 `b0bbdaec73d122a8ac8b75aa55b9e3eb1ff4674edda8fd1409ce7ca664c4dd53`，配置为 `88ff4f7977081bbb2f9bda9396faf639be4ffce962660200d3cf53f855eb778c`，对应冻结 Hand-thesia research profile。最终 Release 实际 exit 0（142.312s），binary 为 `e5bf10f23c69028f278c1ae0166e925d6632ebc8a5aa5cc816054e44af692758`，distribution/staticPreview 配置为 `bc8b00914113b2aabed8c4fd6ec8da214ce96584d1a364e5588dd0003f94a5dd`。实际源成员、链接、符号、优化设置及资源排除共 15 项边界通过。[Debug 产物](research/p3-session-boundary/system-reopen-02/front-ornament-ui-products-11.json)、[Release 边界](research/p3-session-boundary/system-reopen-02/front-ornament-release-boundary-11.json)

审计又直接读取 Debug App 57、Runner 8、UI plugin 2、Release App 41 及当前安装 App 57 项实际成员，均与各自封存清单一致；两条 UI 和 Release 原始日志 SHA、真实退出码及所属进程组终态也匹配。RCP lighting 原始容器字节差异保留：4 个完整 lighting/texture payload 和 header 相同，包装差异已逐字节分类；没有把容器 raw hash 不同改成相同，opaque 字段语义仍未知。[最终产物与运行复核](research/p3-session-boundary/system-reopen-02/audit-p3-final-products-and-runs-01.log)、[lighting 内容核验](research/p3-session-boundary/system-reopen-02/front-ornament-ui-lighting-semantic-11.json)

### 实际验证账据

| 范围 | 实际结果 | 适用身份与证据 |
| --- | --- | --- |
| 独立钢琴直接消费者 | 仅 2 份生产组件源和 34 行 driver 的 swiftc 编译、运行均 0；真实创建并操作钢琴，未链接 Recital。 | [T1 独立审查](research/p3-piano-stage/independent-review.md)；当前 11 项组件/消费者身份、10 项资产及工具输入复核无差异。 |
| T1 原生机构与错配 | 57 定义/145 实例，0 失败/skip；含 88 键、69 制音器、踏板、复位、绑定/JSON/hash 错配及部分失败清理。该批先于编译 helper 修正，按未改组件合同复用。 | [T1 Host 闭环](research/p3-piano-stage/host-01-closure.json)、[当前组件复核](research/p3-session-boundary/system-reopen-02/audit-p3-component-reuse-check-01.log)。 |
| T2 迁移后的研究/绑定 Host | 78 定义：76 通过、2 个显式生成/导出 skip；55 个普通实例 + 149 个参数实例 = **204 实际通过**。未启动暂停的全曲研究。 | [T2 最终审查](research/p3-research-boundary/final-independent-review-01.md)、[计数更正及当前身份](research/p3-session-boundary/system-reopen-02/audit-p3-component-reuse-check-01.log)。早期只读计数把 2 skip 槽计入 206 的原输出保留，不作为执行数。 |
| 既有非空研究输入 | 2/2 通过；5989 旋转帧、6814 触点帧、5113 非空帧、11830 点。96.8s 的 7 点/7 enabled 是实体断言。 | [T3 验证总表及原始回执映射](research/p3-session-boundary/verification-01.md)，同 profile/资源冻结，未生成新曲线。 |
| T3 Archive/取消/身份 | 最后 value-window-05 Archive 32 定义/93 实例，0 失败/skip；原 32 组有效断言保留，身份与迟到覆盖增加。 | [实际 xcresult 解析](research/p3-session-boundary/value-window-05/test-results-01.json)、[独立审查](research/p3-session-boundary/system-reopen-02/value-window05-independent-review-01.md)。Graph/Session/测试到最终未变。 |
| 运行时/舞台/尺寸 | T3 初始 Audio/Foundation/Spatial/Stage/Beams/Touch 32 定义/65 实例通过；value-window-05 Stage/Layout 9/9，通过真实 5989 帧输入。 | [T3 验证总表](research/p3-session-boundary/verification-01.md)、[05 实际结果](research/p3-session-boundary/value-window-05/test-results-01.json)。 |
| 最终 view 的真实 UI 输入 | loading 1/1、19.136s；rapid reopen 1/1、87.970s。各自 Xcode/Host 都 exit 0，独立 Scope/READY/恢复闭环，未改既有测试断言。 | [11 交接](research/p3-session-boundary/system-reopen-02/front-ornament-ui-release-handoff-11.json)、[原日志与退出码复核](research/p3-session-boundary/system-reopen-02/audit-p3-final-products-and-runs-01.log)。 |
| 双端构建与依赖 | T3 两端 Debug/Release 实际成功；后续修改仅 AVP 及文档，最终 AVP 再构建 Debug/Release。dependency 正反例 57、stage installer 10、music installer 11 实际通过，当前工具/相关输入未变。 | [T1 工具闭环](research/p3-piano-stage/tool-gates-closure-01.json)、[T3 验证总表](research/p3-session-boundary/verification-01.md)、[当前工具复用核对](research/p3-session-boundary/system-reopen-02/audit-p3-component-reuse-check-01.log)。 |

### 原生最终效果

最初双端矩阵覆盖实际选择、Satie 静态预览、冻结研究版本与仅音乐切换、暂停/非零 seek/重播/自然 EOF、其他已归档曲目及 Petzold 无归档的明确静态状态。AVP 32%/100%、key hints/beams、谱纸，Mac 三个既有相机、显示开关、关闭和重开均有真实输入。P2 导入与事务完整证据按 73 项未变输入复用；没有破坏用户曲库制造错误。[原生矩阵和复用说明](research/p3-session-boundary/native-01/README.md)

触点已有独立的像素证据：AVP 同 PID、暂停、固定镜头 off/on 至少一个橙点明确出现；实际 AX 为 96.8474，按 last≤t 的保持合同取 96.8333333333 帧，不写成同一时间。Mac 96.8 的俯视原图也有至少一点可见。两个结论均不扩为七点全可见、所有材质通过或专业动作质量通过。[AVP 帧匹配](research/p3-session-boundary/system-reopen-02/touch-frame96-avp-02.json)、[AVP 原图结果](research/p3-session-boundary/system-reopen-02/native-result-01.md)、[Mac 原件入口](research/p3-session-boundary/native-01/README.md)

共享舞台实际两份静态快照均为 781 实体，777 个共同 ID，776 个共同实体全部 JSON 字段相同，唯一变化为 R1Recital 的父节点；已正常完成 32→100→高度→reset→32→返库。快照为 detached、非原子，证明该交接的实际实体复用，不推断中途从无分配或所有 mesh 逐字相同。[几何与实体比较](research/p3-session-boundary/system-reopen-02/geometry-result-01.md)

最终 11 版先重走正常返库→立即重进的已知遮挡反例，再核同眼位仅转向后的面板/琴盖分离、完整 32%/100% 画面、实际 +30cm 和 −17.86663cm 高度下界及 reset、谱面和高度弹窗开关。输入与原图证明控件可用、键面/手没有被主面板覆盖、系统条可辨。原生默认窗口位置和房间外黑区按实际保留，没有加入 window placement、延时、强刷或几何 offset。[最终布局与控制](research/p3-session-boundary/system-reopen-02/front-ornament-native-result-11.md)

11b 播放中真实系统 X 已使 Volume 退出；显式 Home→图标→同 PID Library/Rain→再进播放达到 AX 7.7439s，随后暂停、正常返库。8 秒原录音独立解码为 48k 双声道 s16；4.137291667s 后的 185410 帧精确全零。录制混合 13 个源且 click 无 host tick，不能归为 App 独占音频或精确停止延迟。[原生 11](research/p3-session-boundary/system-reopen-02/front-ornament-native-result-11.md)、[独立音频结果](research/p3-session-boundary/system-reopen-02/front-ornament-native-system-close-record-11b/independent-audio-review.json)

11b 第一次关闭后 App observe 与 Library 激活相邻，公开实现无显式 activate，但不能排除原生 AX 唤醒，因此没有用它单独核销首次恢复。11c 专门排除此混杂：PID 2177 播放 1:12 时真实左系统 X 单击；Volume 于 20:14:02.027Z disconnect，Library 20:14:02.280Z active，均先于首张关闭后纯截图。期间只用全屏 screenshot、公开 Home 和真实图标输入；图标点击后的纯截图也先于首次 App observe，已显示完整 Library/Rain。最后 observe 的 AX error 3 保留，同 PID、原图及原场景日志足以确认结果；没有把 AX 失败称为空树或成功。[归因审查](research/p3-session-boundary/system-reopen-02/front-ornament-native-observe-attribution-review-11.md)、[11c 结论](research/p3-session-boundary/system-reopen-02/front-ornament-native-result-11c.md)、[七条无 App AX 区间命令与场景时间](research/p3-session-boundary/system-reopen-02/front-ornament-native-timeline-11c.json)

### 严格 Release 失败的保留口径

PianoNotation 148 的 Debug/Release、NotationIntegration 202 的 Debug 通过；严格 Release 完整轮的 4 个歌词 issue 没有改成通过。17 对照使用冻结 P1/当前生产源、各自原 helper/原断言和同一既有 raw 观察器：两个共同入口分别构建成功、测试均实际 exit 1；每边 24 实例，P1 7 issues、当前 8 issues。不能称“未插观察器的原 P1 完整 Release target 通过”。[T1 原始边界](research/p3-piano-stage/independent-review.md)、[17 分析](research/p3-release-compiler/release-source-control-analysis-17.json)、[17 关闭说明](research/p3-release-compiler/release-source-control-closure-17.json)

4 个目标歌词 pair 在该共同条件下，两版 XML、对应 raw 操作数及 full13 的结果逐字匹配，同为 95 个 RGB 像素/285 字节的 ±1 差异、alpha 不变。这支持它们在该观察条件下已存在，不支持全 202 等价或 SDK 根因。另有两对 editorial 只在 17 的同条件下匹配；当前 glissando/timewise/reference=false、当前 slur/timewise、P1 wavyLine/partwise 未获完整匹配，仍属未判定，不能统一贴“历史失败”标签。未应用 14/15/16 的实验候选，未放宽 golden、阈值或断言。本阶段按已接受的架构交付边界保留这些质量问题，后续纸谱工作必须沿原失败继续，不以 P3 Go 冲销。[17 分析与逐 pair 结果](research/p3-release-compiler/release-source-control-analysis-17.json)、[审计读取](research/p3-session-boundary/system-reopen-02/audit-p3-raw-counts-and-baseline-01.log)

### 未覆盖、原因与影响

| 条件 | 原因、已有替代证据及下一步 | 对 P3 的影响 |
| --- | --- | --- |
| Mac 从非 1 倍 zoom 复位 | 现有 Peekaboo 无 pinch/magnify，产品仅 MagnifyGesture，无滚轮/AX 缩放入口。实际三相机和窗口链已验，源码未改；具有合法放大手势的执行环境再验非 1 倍复位。 | 保留明确未测，不以 zoom=1 双击冒充通过；本次未修改相机合同，不阻塞阶段架构交付。 |
| 快速反向的“来源仍连接、dismiss 已发出”狭窄区间 | 已命中 disconnect 后、迟到视图退场前的实际尾段；日志未提供所有 SwiftUI UUID。Host 对请求/owner/迟到确定性断言与最终真实快速重进共同补证；若该更窄时窗成为新问题，再按真实事件补验。 | 不声称所有原生竞态已覆盖；最终固定身份实现及已复现故障的回归已过。 |
| 加载关闭瞬间 Task 是否仍在内部 prepare | 原生可证 loading UI 可见时发起真实关闭、返库并退出 Volume；快照到 handler 有间隔。内部 prepare 已进入后的取消/迟到由 Host 覆盖，不加产品日志或人为延慢。 | 不阻塞已验用户行为；不声称精确到内部指令的原生时序。 |
| 所有 GPU 材质、全动态 scene/mesh | 已有同模型/配置/SDK 的历史 Metal 31/32/33 buffer 错误；216MB 动态 scene 超过既定 128MiB cap，未取到 JSON。实际琴、人、纸谱、触点正证据与静态实体/Host 分开保留。 | 不推断 GPU 全绿或错误根因；现有可见性门已独立核销。改渲染或资产时另验受影响项。 |
| 默认世界位置、全部眼位/全高度笛卡尔组合 | 原生窗口默认偏移和有限视点不提供连续世界位姿证明；最终同眼位旋转与实际 32/100/可达高度证明已发生的遮挡修复。 | 不宣称修正默认 placement；没有已证实的最终控件遮挡，未来可复现新位置问题再定位。 |
| 真机、第二输出设备、长时或专业听评、R1 全曲动作质量 | 当前只有专用 visionOS 27.2 Simulator 和现有 Mac；第二物理输出设备当前不可用。P4 双进程音频验证已在授权范围、尚待执行；新曲线、holdout、T22、notation83 继续暂停。已有冻结动态输入与短音频足以检查本次消费/释放。 | 保持原 R1 状态；P4 承接实际音频 owner/图生命周期，不能借本审计签发硬件或专业质量结论。 |
| 当前 Mac 产物与 sandbox 偏好持续存在 | 最初实测后，原 Mac 产物及一条 sandbox 偏好在 08 前已外部缺失，来源未知；没有覆盖恢复，也不冒称当前仍是旧 binary。原实测有精确身份且 593 项相关源码/输入未改。 | 复用历史实测的限定范围；P4 使用新鲜 Mac 产物/偏好基线。 |
| 全部历史临时文件归属 | 4 个原 CAF、3 个 reality 文件按 before 保留；本轮新文件已消失，不把历史文件计为新泄漏或擅删。 | 已验 owned 释放；历史清理由 P5 在明确归属后处理。 |

这些限制与本阶段实际改动、可用环境和既定暂停范围对应，没有为绕过失败新增“绿灯”条件。Mac/Shared、研究与工具的复用有当前逐项身份；受影响 AVP 生命周期和布局由最终产物补验。P3 不提前改变 Audio 输出图策略，不新增 T22 或纸谱生产方案。

### 文档、用户状态与交接

当前 [architecture.md](../../../docs/architecture.md) 的组件所有权、UUID 值窗口、目标 active 交接及 topFront ornament，[data-flow.md](../../../docs/data-flow.md) 的请求/迟到链，[testing.md](../../../docs/testing.md) 的真实测试入口与 `PianoPerformance` 包名均已核对；P4 计划同步移除已由 P3 完成的旧 AVP 请求桥接假设。旧审计、旧 Red 和暂停研究记录未改写。

最终 11c 在结束 App 前已确认只有历史 4 CAF/3 reality；原 AVP 偏好、曲库索引与选择恢复，真实 native handoff 完成，按 PID/argv/start 精确清理本轮 App。受验正式 11 安装保留；没有回填未知 Mac 状态。最终 16 项后核为真，没有 owned App/Runner/Roamer、socket 或进程组残留；GUI/heavy 租约已归还。[11c 后核](research/p3-session-boundary/system-reopen-02/front-ornament-native-after-11c.json)、[11c 时间线](research/p3-session-boundary/system-reopen-02/front-ornament-native-timeline-11c.json)

本次审计确认两笔提交父子关系、当前 HEAD、工作区/index clean，源码和安装成员未因提交改变。未推送、未建 PR、未开始 P4。阶段 Go 交回主执行流复核；后续按现有 P4 任务顺序继续，不把上述未覆盖项记成新通过。[最终只读封口](research/p3-session-boundary/system-reopen-02/audit-p3-final-products-and-runs-01.log)
