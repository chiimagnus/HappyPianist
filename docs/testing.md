# 验证与测试

测试以实际用户需求、失效不变量与最终可观察结果为准。
构建、自动化、模拟器、真机、音乐听评和动作研究证明不同的事实，不能相互替代。

当前原生验收范围仅为 visionOS 27.2（Xcode 27.2）。
旧系统的向后兼容性不在本阶段测试范围，不下载、安装或启动旧版 runtime，不把旧版未测列为验收阻塞或补测事项。
在当前基线上仍须完整覆盖适用的用户操作、异常恢复、性能、资源生命周期及真机条件；
不得以缩小 OS 矩阵为由减少其它验收。

<a id="independent-capability-acceptance"></a>
## 独立能力验收

模块迁移须同时验证[职责与能力保全](architecture.md#independent-capability-contract)、依赖闭包和真实消费者。各证据不能互相替代：

- 在不携带产品、宿主及无关包的独立目录，用实际公开 API 执行模块承诺的能力；核对正式与测试 target 的完整依赖、构建产物和模块搜索路径，不借用旧缓存取得被排除模块。
- MusicXML 的外部消费者只普通 `import MusicXML`，通过类型化文档完成读取、筛选、结构处理、来源与错误检查；不得使用 `@testable`、隐式重新导出或自行解析 XML 补齐已有格式语义。中立模型上的通用计算不要求由 SDK 重复实现。
- 按原断言所验证的真实职责确定测试归属。格式语义、通用规则和模型映射分别验收；迁走测试、缩公开能力或仅比较最终产品结果不能证明 SDK 保全。来自上层的既有格式断言也应在 SDK 获得覆盖。
- 复用同一依赖 checker，以真实失败的隔离负例验证依赖、import/公开类型泄漏和能力缺失；独立消费者与生产实际接线同时通过。不得为检查方便新增第二套通用门禁框架。
- 同输入比较源事实、身份、类型化结果与映射结果，保留原 oracle、历史失败和精确差异。已明确批准的来源保真修复须逐字段记录原因、影响与真实运行结果，不改旧期望或放宽其他字段。
- 容量和取消比较完整工作量：SDK 完整类型化解析、结构处理、映射与端到端准备分别计量；原始树构造时间不能冒充完整解析性能。按既有输入、退出状态、峰值内存和可重现调用顺序核对。

格式边界的具体输入、原断言对应及已批准字段差异由[架构 P2-T1](../.github/features/architecture-refactoring/plan-p2.md#p2-t1)持有；准备边界归 [P2-T4](../.github/features/architecture-refactoring/plan-p2.md#p2-t4)。准备迁移须逐字段比较既有完整结果及错误优先级，类型所有权变化逐名声明；静态入口新增允许的输入与来源诊断丢失修复分别验收，不能整体忽略 fallback。普通 import 的静态消费者使用实际 manifest 和新建构建缓存，执行真实纸面渲染并核验无 PianoPerformance/CPianoContactQP 的 target 与最终链接闭包。保留首次冷渲染失败及真实调用顺序，不通过预热或放宽像素断言覆盖旧 Red。长期文档不另建一套实验状态表。

<a id="notation-engine-acceptance"></a>
## 专业钢琴记谱引擎验收

记谱引擎的研发与阶段验收在 macOS 独立闭环执行，不启动 Vision Pro Simulator 或真机，不以 App 启动为前提。此约定只适用于 `piano-notation-engine`，不改变 R1 的 visionOS 产品验收、部署目标或已有失败记录。

- 独立格式、事实与排版模块使用 `swift test --package-path Packages/<包名>`；PianoNotation 仅依赖 MusicCore。用实际字体、布局、Canvas / ImageRenderer 和纸面输出验证真实像素，不只断言中间模型。
- HappyPianistCore 的共享集成测试核对 MusicXML、ScorePreparation、演奏事实与实际谱面渲染。历史 Host 断言若仅验证共享引擎，则按职责迁入现有包测试，保持原夹具、参数、严格像素/事件判据与实际执行数；不新建平行渲染器。确需原平台的 golden 单独保留，不直接用 macOS 哈希覆盖。
- Debug/Release 的语义、几何、实际像素、完整曲谱、导出文件、取消/恢复与性能按对应阶段核销，参考成熟制谱输出并进行专业视觉审查。macOS 离屏结果不证明 visionOS 帧率、空间交互或显示一致性；这些专属条件交 R1 补验。
- 仅当共享测试不能验证且现有 [macOS App](configuration.md#mac-recital) 已提供真实选曲、乐谱、导航、无障碍或播放等入口时，使用该 App 核验，优先隔离测试数据。当前 Mac 欣赏入口没有 AVP 曲库导入/修订 UI；真实文件事务和编码输出在隔离测试中执行，AVP 独有文件选择、导出、导航与空间交互归 R1。不得为测试新增 Mac 产品入口、专用 App 或 GUI 框架。未覆盖的 macOS 产品条件及专业引擎条件仍如实记录；独立引擎阶段不以 AVP Host、Roamer 或真机为门禁。

### 选择性测试与集中回归

| 时机 | 执行范围 |
| --- | --- |
| 日常实现与工作包交付 | 默认 `swift test --package-path Packages/<包名> --filter '<实际 suite 或测试名正则>'`。先 Red→Green，再覆盖变更及共享 helper 的全部受影响测试、跨包真实消费者和必要原生墨迹；通常先用 Debug，涉及优化行为、数值、时序或 Release 专属路径时补 Release。依赖契约变化执行 `make check:dependencies`。 |
| 多工作包合流 | 由集成者按实际变更闭包合并回归范围，在共享接口稳定的合流检查点统一执行受影响包完整回归；不因每个候选或原子提交重复同一套双配置构建。共享基础契约变化、影响范围无法可靠确定或定向回归出现关联失败时，提前扩大到必要完整套件及配置。 |
| 各阶段 Gate | 对最终组合源码执行对应阶段要求的完整 Debug／Release、实际曲谱、离屏绘制及适用性能／导出验收，开启全部适用 opt-in，执行依赖门禁。缺少必要结果不得给 Go。 |

选择测试入口不缩减受影响功能的参数、异常、边界、极端条件及可行组合；也不放宽 oracle 或删除测试。昂贵的全语料和视觉 sweep 默认集中在合流及阶段验收，当前改动直接影响这些条件时执行相关专项。记录选择依据、源码／配置身份、实际执行数、失败／跳过及退出状态；仅在能证明未受影响且环境、输入、断言仍适用时复用旧证据。定向通过不等于全量通过，尚未执行的必要回归如实记录。

视觉测试的完整 RGBA8 墨迹扫描使用仅供 `NotationIntegrationTests` 的 `NotationRasterTestSupport`（Apple Silicon NEON，Debug 仅优化该 C target）；保留原生 Canvas／纸面渲染、严格颜色阈值、坐标边界、行带、完整 SHA-256 和证据文件。共享扫描的标量对照覆盖向量边界、阈值及随机输入；不得以减少像素或断言换取速度。2026-12-15 在 `093513a3` 冻结源码的 12 个谱表分组实例中，测试执行从 18.068 秒降至 6.660 秒，96 份产物逐字一致；真实 RGBA 微基准的扫描内核约 270–377 倍加速（不含渲染与哈希），后续同一组六项视觉与来源回归从 38.864 秒降至 5.548 秒（含新增 18 个标量 oracle 实例），六通道色彩积分及采样内核约 309–416 倍，270 条探针输出、26 份产物及 108 条既有失败一致。节拍器扫描内核约 554–728 倍；9 个原有集成实例从 154.934 秒降至 17.659 秒（另含 16 个标量 oracle 实例），280 份产物逐字一致。有序坐标和红蓝边界共享扫描进一步将八组原有集成测试从 410.559 秒降至 41.130 秒（含 18 个新增标量对照实例）；233 张 PNG 逐字一致、279 份证据内容及 6 条既有失败一致。边界与坐标内核分别加速约 386–434 倍、59–62 倍。低对比度边界与四图 RGBA 差分进一步将七组原有测试由 58.611 秒降至 14.218 秒（含 36 个标量对照实例），全部通过且 168 条视觉探针一致。纸面谱线与颜色质心扫描进一步将五组原有测试（80 实例）由 25.421 秒降至 4.423 秒（含 20 个标量对照实例），全部通过、90 条探针和 22 份证据内容一致。剩余全图颜色判定、符干差分索引和严格视觉基准复用已有精确扫描：四个语义组分别 39.958→12.254、40.552→6.294、36.399→6.675、4.224→1.257 秒；90 条探针、所有 PNG/MusicXML 及结构化事件内容一致，36 个数值 JSON 的 Swift 反射字符串存在字典顺序差异。与源修复合流后 10 定义/57 实例全部通过。仍未证明全套回归达到 100 倍。

对已构建的同一宿主测试二进制，独立且互斥的选择器可分为多个 `swift test --skip-build --filter` 进程并行执行；分别设置独立 `NOTATION_TEST_TEMP_DIRECTORY`、`TMPDIR` 及适用证据目录（macOS Foundation 不保证采用 shell `TMPDIR`），禁止同时重建或共用可写夹具，逐个核对退出状态、实际参数实例及证据。2026-12-15 同一组七个视觉测试的两轮单进程／四进程墙钟分别约 16.25–16.28／9.08–9.37 秒（含启动开销），全部测试及 168 条探针一致。仅对已确认独立的选择器使用，不代替完整阶段 Gate 或独立冷进程验收。

日常谱表分组验证继续读取真实 MusicXML 文件、绘制完整滚动谱和纸面、计算原有像素断言；仅在设置 `HAPPYPIANIST_GROUP_EVIDENCE` 时额外写入 PNG、原稿及 JSON 证据，否则回收本次临时输入。纸面点坐标快照移除了从未被断言使用的重复哈希。四组定向 Debug 测试默认执行 17.965→7.849 秒，显式证据模式通过，204 份输出与旧证据逐字一致。正式验收仍开启所需证据环境。

彼此独立、受 `@MainActor` 限制的 macOS Debug 视觉测试，可使用 `Tools/Testing/test-notation-shards.py` 将 2–4 个明确的测试组在同一构建二进制上分进程并行。工具仅构建一次，核对唯一测试发现、实际定义与参数实例、退出状态及二进制哈希，每组显式设置独占 `NOTATION_TEST_TEMP_DIRECTORY` 和适用证据目录；以新目录保留回执。源码及 scratch 必须由调用者独占，测试组不得依赖跨测试顺序或共享可写资源。显式证据变量通过 `--evidence` 传入，不共用外部输出路径。示例：

```sh
python3 Tools/Testing/test-notation-shards.py --scratch-path /path/to/isolated-build --cache-path /path/to/cache --output /path/to/new-run \
  --group partGroupGraphsReachMappedColumnsAndBothNativeSurfaces partGroupNamesAndTimeFollowSelectedHiddenAndRestoredFrames \
  --group pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath \
  --evidence HAPPYPIANIST_GROUP_EVIDENCE --evidence HAPPYPIANIST_POINT_COORDINATE_EVIDENCE
```

同一 Debug 二进制的 22 定义／72 实例实测墙钟 77.300→30.757 秒（2.51 倍），594 份证据逐字一致；分组工具复验全部通过。此入口只加速明确独立的选择性回归，不替代完整 Gate、首次冷绘制、进程内顺序与时序验收；Release 分组尚未实测。

`GrandStaffNotationVisualGoldenIntegrationTests` 在 macOS 专属测试中保留标准视口的原始 `800×320`、谱距 `14`、滚动 tick `960`、显示倍率 `2` 和栅格倍率 `1`；另验 `640/800/1200` 点宽、明暗主题、`1×/2×` 的完整双谱表及真实纸面输出，共 14 份像素基准。原生 Canvas 直接渲染到不透明 sRGB 位图，逐字节 SHA-256、采样墨迹和同进程重绘必须完全一致；纸面仍调用实际 `GrandStaffScorePaperRenderer`。`standard-visual.musicxml` 与 AVP 原测试共享，独立 Verovio 制谱与人工审图核对音符、休止、谱号、调拍号及高亮身份。此夹具回归不代替复杂曲目覆盖或 P2 排版质量验收。

从仓库根目录运行以下两条命令。独立构建目录可按实际工作区替换；重复冷进程时沿用对应配置并加 `--skip-build`，记录源码及二进制身份、实际执行实例和退出状态。纸面首次渲染另以 `--skip-build --filter writtenPaperKeepsStrictMacOSPixels` 单独启动测试进程，每次仍比较两份完整输出。

```sh
swift test --package-path Packages/HappyPianistCore --scratch-path /Volumes/CRH/HappyPianist-NotationBuilds/p1-golden-macos-20261214/live --jobs 2 --filter GrandStaffNotationVisualGoldenIntegrationTests
swift test --package-path Packages/HappyPianistCore --scratch-path /Volumes/CRH/HappyPianist-NotationBuilds/p1-golden-macos-20261214/live --configuration release --jobs 2 --filter GrandStaffNotationVisualGoldenIntegrationTests
```

`visual-macos.golden.txt` 固定当前 macOS 27.3／Xcode 27.2／Bravura 的严格结果；不自动重录、不按 OS 版本跳过失败、不放宽差异阈值。原 visionOS `visual.golden.txt` 及标准图断言仍保留，历史失败交 R1 原平台补验。相同字体和曲谱的历史源码重放、真实几何变化、跨平台语义颜色差异及独立审图依据见[本地标准图调查与复验](../.github/features/piano-notation-engine/research/p1-golden/verification.md)。当前 macOS 通过只证明该环境的共享引擎结果，不声称复原旧 visionOS 首次出图环境。

2026-12-15 的来源边界收口对两份旧 oracle 作过明确审批的迁移：几何快照按真实小节 owner 分开前小节尾踏板与后小节首音的同 tick 列，纸面按已选书写范围的空间中点居中。
独立的旧算法回算与原生单因子重放能精确复现原结果，见[因果核验](../.github/features/piano-notation-engine/research/p1-final-golden-diagnosis-20261214/verification.md)；对应实际修订及原测试 Green 见[收口回执](../.github/features/piano-notation-engine/research/p1-gate-source-fixes-20261214/verification.md)。
只更新 geometry 的横坐标和 macOS 的一条 paper 记录，保留全部严格等式、另外 13 条像素基准及 visionOS 原件；这次批准不授权后续自动重录，最终组合仍须集中 Gate。

## 运行入口

| 范围 | 命令 |
| --- | --- |
| SwiftPM / Xcode 依赖边界 | `make check:dependencies`（隔离正反例：`python3 Tools/Build/test-check-spm-dependencies.py`） |
| 环境与设备 | `make doctor`、`make destinations` |
| 共享 Swift 核心 | `HappyPianistCore-Package` scheme（见下文） |
| 独立音乐事实与格式包 | [`MusicCore`](../Packages/MusicCore/README.md)、[`MusicXML`](../Packages/MusicXML/README.md)、[`MIDIFile`](../Packages/MIDIFile/README.md)、[`MIDIIO`](../Packages/MIDIIO/README.md)、[`PianoNotation`](../Packages/PianoNotation/README.md) 与 [`ScorePerformance` / `PianoPerformance`](../Packages/PianoPerformance/README.md) 的独立 package tests |
| visionOS 27.2 Simulator | `make build:simulator SIMULATOR_ID=<udid>`、`make test:simulator SIMULATOR_ID=<udid>` |
| 原生 XCUITest | `HappyPianistAVPUITests` scheme（见下文） |
| Roamer 空间 XCUITest | [取景、录制与空间操作](#roamer-取景与录制)（`Tools/Testing/test-roamer.sh`） |
| Vision Pro | `make build:device`、`make test:device DEVICE_ID=<udid>` |
| R1 离线工具与资产检查 | [演奏导出](../Tools/PerformanceExport/README.md)、[钢琴资产](../Resources/Piano/README.md)、[人物制作](../Tools/Performer/README.md) |

App Host Tests（`HappyPianistAVPTests`）及共享包采用 Swift Testing；独立 `HappyPianistAVPUITests` target 使用 XCTest/XCUIAutomation。
各测试入口分别验证不同层次，不能以 App 测试代替独立 package tests，也不能以 Host Tests 代替真实 UI 导航。各独立 package 的测试不包含在 HappyPianistCore-Package 的测试计数中。PianoNotationTests 覆盖独立几何、字体与渲染；NotationIntegrationTests 覆盖 MusicXML、ScorePreparation 与记谱之间的真实交接。ScorePreparationTests 覆盖产品选择、演奏解释及显式组合；WrittenScorePreparationTests 通过普通 import 验证独立静态入口、来源诊断、反复书写身份和确定性预取消。

Swift Testing 的精确叶选择器使用实际完整函数签名，保留括号；当前无参入口例如 `'-only-testing:HappyPianistAVPTests/grandStaffNotationStandardImageRendererMatchesVisualGolden()'`。
每次定向运行同时核对原始日志与 xcresult 的实际叶节点、非零执行数、失败／跳过及退出状态；`exit 0` 加 `0 tests` 不算通过，也不能只读开头 XCTest 的零条输出而漏掉后续 Swift Testing。
分开记录定义数、参数实例数和各次运行；同二进制复验另核实际可执行文件与 xctestrun 身份，不用 HEAD 或 `test-without-building` 推断。

`MusicXMLMeasureStyleTests` 保留小节缩写源属性和作用域；`WrittenMeasureStyleProjectionTests` 核对实际访问、源谱身份、原事件不变、声部排除、符干及符杠、原生绘制和纸面分页。多小节休止、整小节反复、拍反复及有／无符干斜线作为同一语义族验收，独立字体目录核对反复字形。

缺省 note type 的回归分别核对 MusicCore 精确时值推断、MusicXML 缺省事实、ScorePreparation 静态/演奏准备与反复后的布局；`notationOmittedTypesMatchExplicitRhythmInk()` 在三种视口和两种主题比较实际墨迹与显式时值对照。取整后与标准时值偶合的原始比例不得误判，无法确定的类型须有明确诊断。`notationPrintoutControlsMatchIndependentInkControls()` 验证可见音符与休止的附点、音符加线分别受源打印属性控制，休止的加线字形不受 print-leger 影响；源书写时值与演奏事件保持不变。`notationHiddenPrintoutComponentsDrawOnlyIndependentInk()` 使用实际像素差集验证隐藏主体显式显示的附点和音符加线，不产生符头、符干、休止符或变音符墨迹；反复和混合和弦另由 NotationIntegrationTests 验证。`notationAugmentationDotsUseIndependentWrittenInk()` 核对两附点各自的书写位置、颜色、透明度、字号及隐藏控制；`notationInvisibleSpacingChangesOnlyRhythmicPlacement()` 对比隐藏音符／休止的缺省、显式占位与不占位，检查实际绘制及间距。Core 检查反复后的有序附点源属性及演奏不变性，PianoNotation 独立检查书写位置、字号与实际测量边界。
`notationWrittenStemsUseIndependentColorAndEndpoints()` 检查符干颜色、透明度、相对端点位移、过度缩短、隐藏及连杠的实际绘制；独立 PianoNotation 测试在不同谱距核对绝对／相对端点和符头附着，Core 验证原始属性、反复及演奏不变性。
`notationWrittenBeamStylesUseIndependentLevelAndHookInk()` 核对跨小节与跨谱表、隐藏组首、两次反复、各级颜色、透明度及钩状符杠的原生墨迹；Core 核对源属性、八级符杠、冲突颜色及裁切身份，不改写演奏计划。
`notationDoubleStemsAndRestStemletsUseConnectedNativeInk()` 对比双符干与单符干、颜色／透明度／隐藏控制，并用像素接触验证短干连接真实符杠；Core 验证反复、双向连接身份和演奏不变性。
`notationNoteColorInheritsIntoNativeInkWithIndependentOverrides()` 在三视口、明暗及两谱表比较音符/休止的缺省颜色、显式覆盖、无效值、透明与隐藏附点，检查324次实际绘制；Core 验证共享符干样式优先级、隐藏成员、独立符杠、反复和演奏不变性。
`notationOrdinaryAccidentalsUseIndependentSizeAndPositionInk()` 覆盖四种音符尺寸、两谱表、三视口和明暗主题，48组共720次绘制；Core 验证独立缩放、实际锚点、等价坐标、反复、隐藏、无效值和跨视口墨迹保留，PianoNotation 验证固定位置和自动列的实际墨迹避碰。
`notationArpeggiateGroupsUseWrittenEndpointsAndColors()` 在同谱表／跨谱表、同编号／异编号、三视口及明暗主题核对24组216次原生绘制；夹具核对实际 1/4 谱首的测量路径及其后的正文起点，像素预期使用布局正文坐标与渲染器返回的画布平移。Core 验证源声明身份、反复、方向、编号等价、隐藏及重叠声明的演奏诊断。

`notationNonArpeggiateStylesUseMeasuredBracketInk()` 核对同谱表／跨谱表、三视口及明暗主题的 12 组 192 次实际绘制，覆盖端点坐标、独立 X、颜色优先级、透明度、非法值及隐藏；Core 核对原谱身份、反复、演奏不变性、实际墨迹范围与跨视口保留。

`notationTieAndSlurUseWrittenCurveInk()` 核对两谱表、两种曲线、三视口与明暗主题24组504次实际绘制，包括四类线型、虚线间距、独立端点、曲线方向、控制点、颜色、透明度、隐藏及非法值回退；PianoNotation 核对贝塞尔及波形几何，Core 核对源属性、反复身份及演奏不变性。

`notationCurvePairingPreservesContinuedAndLocalInk()` 核对两谱表、三视口及明暗主题的12组132次绘制；MusicCore 核对编号1–16、等音、跨谱表、重复编号、含歧义及反复截断，Core 核对续接控制点、隐藏与单音延音线的出现身份。
共享核心同时声明 visionOS 与 macOS 部署目标；可在 Mac 上运行 `swift test --package-path Packages/HappyPianistCore` 验证共享逻辑。宿主测试不替代 visionOS 原生验收，也不代表新增产品平台。

按[配置](configuration.md#原生-app)核对设备 UDID 与实际 runtime。
在仓库根执行以下命令，只选择 `-showdestinations` 列出的 visionOS 27.2 Simulator：

```sh
cd Packages/HappyPianistCore
xcodebuild -showdestinations -scheme HappyPianistCore-Package
xcodebuild test -scheme HappyPianistCore-Package \
  -destination 'platform=visionOS Simulator,name=Apple Vision Pro,OS=27.2' \
  -destination-timeout 60 -parallel-testing-enabled NO \
  -test-timeouts-enabled YES -default-test-execution-time-allowance 120 \
  -maximum-test-execution-time-allowance 300 CODE_SIGNING_ALLOWED=NO
```

测试入口、timeout、日志和资源配置以 Makefile、Package.swift 和 Xcode scheme 为准。
macOS MCP 的 `run_command(background=true).timeoutMs` 限制整个进程寿命，应覆盖内部测试总预算及回执收尾；
短时轮询使用 `wait_command.timeoutMs`，不要缩短 `run_command` 的执行期限。
`make test:simulator` 限制 Simulator boot（180 秒）、destination 查找（60 秒）及整次 action（默认 900 秒）；
`make test:device` 使用相同 destination 查找和单测试 timeout（默认 120 秒、最大 300 秒）。
独立 UI scheme 默认单测试 300 秒、整次 action 1800 秒，以覆盖约 204 秒的完整基准曲目播放及连续真实窗口交互。
Simulator 超时会终止独立进程组并保留诊断；受控异步测试使用有界等待，不用无界 `Task.yield()` 轮询。
需要时覆盖相应 Make 变量，不移除边界掩盖卡死；完整日志使用 `XCODEBUILD_FLAGS=`。
Makefile 的报告默认在 `.build/TestResults`；`make clean` 清理 App scheme 与本地测试报告。

## R1 原生接触几何

`PianoHandFullModelIntegrationTests` 用合成完整面夹具区分两类拒绝：有原面身份的退化面必须冻结其影响块，只能保留独立块的已校正更新；缺少可核验原面身份的 Native 顶点数量错误必须全局拒绝，保持零步和原值。
两类夹具先核对实际失败原因及面／顶点身份，再检查真实试探；保留原 16 次共享试探上限、材料位移、关节／CMC 域、校正路径来源及每个接受端点的完整 Native clear 门。
使用 `swift test --package-path Packages/PianoPerformance --filter PianoHandFullModelIntegrationTests` 运行；需要逐试探证据时，将 `HAPPY_PIANIST_FULL_MODEL_TRACE_DIR` 指向本轮新建目录，记录失败原因、原面身份、保留路径与最终结果。修改测试后须重新构建，不能用旧 binary 的 `--skip-build` 结果验收新断言。
这些是求解器契约回归，不替代原生资产、连续路径或 R1 完整演出验收；薄壁两端 clear 而中间穿越的原反例继续保留。

`RecitalPianoContactSurfaceTests` 从实际打包钢琴捕获全部 88 键，在零、半、满键深逐顶点对照实体的原生 Float 变换，核对配置触点、有限边界及完整闭体内外；开口体、无顶平台、独立同高平台、缺失网格和非法键深必须拒绝。
当前可接触支撑域采用原始有限顶平台三角，保留实际高度与边界。倒角及侧面仍全部参与闭体碰撞；落在平台外的候选只是不属于当前支撑域，不能据此宣称物理不可达。旧的“上半部全部朝上”假设不适用于当前倒角网格。

`RecitalNativeHandRigTests` 与 `RecitalSkinSurfaceTests` 核对实际 Rain 的 model/part、原始顶点与三角身份、双手共用部件和全部蒙皮槽，验证十指独立小扰动的 Core／原生 Float 一致性。固定指腹使用静止参考姿态选出的原面，移动后不重新选面；缺失标定、错误原索引及换手表面须拒绝。交换 rig 的左右或指序但未更新受信 SHA 必须在实际 Stage 入口被拒，新签署的标定仍需独立解剖审查。
需要区域可视证据时，在测试进程中设置 `HAPPYPIANIST_NATIVE_PAD_OUTPUT` 为新的 JSON 输出路径，保留原材料身份并与 Roamer 实际画面分别核对。工程搜索轴域不等于自然活动域，静态显示和小扰动通过不证明连续触键、碰撞安全或完整演奏。

可信写出另由 `solverCaptureValidatesTheActualNativeModelBuffers()` 核对：求解器使用的同一次原生捕获必须匹配合同的几何、全部蒙皮槽、骨架与 inverse bind matrices；捕获的原始 TRS 固定通道先与同版源绑定逐位对照。
`RecitalNativeHandRig.nativeOutput` 与共享姿态采样器复用只接受旋转的构造入口，固定平移／缩放来自受信源静止姿态，必要解剖父级补偿按同一规则重建。不得把原生矩阵反复分解成 TRS 后再放宽固定通道门限。
原生回归覆盖零参数、小扰动、共享中点及十指独立运动，实际写出的 TRS 还须经原生 Float 重放并复测原材料位置；实质剪切、伸缩、未许可平移、缺少可信绑定和外部固定通道的一个 ULP 改动均须拒绝。内部浮点运算的等价检查只适用于这条受信构造路径，不能自动修复外部坏姿态。
2026-12-12 的同版原生回执保存在 [本地绑定验证记录](../.github/features/r1-recital-performer/research/2026-12-12/native-binding-validation/)：原先重复矩阵分解造成固定通道差异，改用原始 TRS 后，393 骨源值逐 Float32 位一致，六组实际静止／扰动／采样／消费者诊断的固定通道、矩阵和所测手部材料往返差异均为零；Core 与原生 Float 材料位置差异另计，最大约 0.195 µm。
冻结完整源码的研究配置回归为 57 个测试定义、147 个实例，默认配置专属门为 2/2；两者实际使用 ZIPFoundation 0.9.21。发现解析版本变化后，保留原回执并用 `-onlyUsePackageVersionsFromResolvedFile -skipPackageUpdates` 锁回项目已有 0.9.20／`22787ffb`，真实曲谱准备、原生捕获、写出及研究加载链补验 1/1 通过，所有非计时结果与前次相同。版本身份须同时记录 manifest、`Package.resolved` 和实际 checkout，不能只凭复制时的锁文件推断。该零迭代诊断没有接受动作步，首个 G2 指腹距有限键帽约 56.38 mm，尚未触键。

## 依赖门禁

`make check:dependencies` 使用 Python 标准库、SwiftPM manifest 的结构化输出及实际 Xcode 工程引用检查包级、target 级依赖和仓库内模块的源码 import，并核对两个 App 都编译全部 `Shared/` 源码且不引用对方的 Swift 文件。
同一门禁拒绝两个宿主根目录及功能内重新出现 Models、Services、ViewModels、Views 分组；类型名、文件名及独立 `Resources/` 中的模型路径不受此目录约束。隔离夹具同时核对根层、功能内的回流反例与合法功能、资源名称。
检查不构建、不启动模拟器、不下载依赖。因包含 Roamer 测试工程，需按现有配置将 Roamer 置于同级目录。ZIPFoundation 是已审核的外部依赖边界，实际版本解析与 SDK/Swift 语言检查仍由构建工具负责。

模拟器及真机 Make 测试入口先执行同一检查；独立 package 阶段验收前也执行。MusicXML 及其独立测试的依赖闭包仅含本 SDK、ZIPFoundation 和必要系统库，门禁不再允许 MusicXML → MusicCore 过渡边。
独立 SDK 测试和普通公开消费者须同时保全既有类型化格式语义，按[独立能力验收](#independent-capability-acceptance)核对；依赖图通过不能代替实际能力验证。
ScorePerformance 的生产与纯值测试 target 闭包只允许自身和 MusicCore，生产源码只使用 Foundation、Swift 与 MusicCore；同包的求解器 target 也不能进入事实闭包。现有隔离夹具分别拒绝格式依赖、引擎/QP 闭包、格式/平台 import 和重新导出。
独立值测试保留原物理 roundtrip 断言；带真实调度/接触的坏计划不回退测试继续验证现有消费者，不能用纯值检查替代。新增依赖或独立性迁移须同步维护此检查及隔离夹具，不绕过门禁。

书写点方向专项由 `notationWrittenDirectionsRenderMeasuredSourceInkNotPlaybackEvents()` 验证 26 种标准力度、14 种节拍单位及两谱表、三视口、明暗主题的复合控制；MusicXML 核对八种导入组合、源顺序、书写／演奏位置及反复身份，Core 核对点方向与演奏事件隔离、父级 placement 和同方向实际墨迹间距。PianoNotation 独立验证字形边界及内容排列。

方向跨度源配对专项核对编号复用、不同族、文档与音乐顺序、跨谱表、内部反复及废弃起端；踏板控制器专项验证同时存在的 damper 与 sostenuto、视觉断线／续线不生成控制事件、反复后的独立控制器序列和原谱身份，以及 CC64/CC66 进入实际演奏计划。

## 专业记谱对照

曲谱基线、规范核销和语义断言位于 Feature `piano-notation-engine`。58 个原 Host 共享视觉定义已迁入现有 `NotationIntegrationTests/GrandStaffNotationVisualIntegrationTests.swift`，保留原参数、source/control、严格像素与演奏判据，以及实际 Canvas / ImageRenderer 捕获路径。默认执行其中 54 个定义／56 个参数实例，4 个 opt-in 定义未执行；全部适用开关开启后为 58 个定义／66 个实例。仅写出研究 PNG 的条件分支不属于测试启用 gate。

| 环境变量 | 独立测试 |
| --- | --- |
| `NOTATION_REFERENCE_PROBE=1` | `notationProfessionalReferenceProbe()`：13 份原谱的身份、真实准备链与原生画面 |
| 同上，并设 `NOTATION_REFERENCE_SWEEP=1` | 同一测试：480/800/1200 pt 视口、全部小节起点、三次布局计时及同谱表异起点符头候选重叠 |
| `NOTATION_SEMANTIC_RED=1` | `notationSourceRuleChangesPixels(_:)` 的 7 组原规范判据、`notationLegalSostenutoFactsAreNotOmitted()`，以及两版萨蒂各 12 个发夹区间的身份、几何和实际墨迹；原断言失败仍须调查，不能按历史开关名称视为允许失败 |

完整 ReferenceProbe 通过 `NOTATION_FROZEN_SCORE_DIRECTORY` 指定本地数据目录，按原 SHA-256 选择四份私有冻结输入；缺失输入仍按原断言失败。两版公共萨蒂使用与原件逐字相等的包测试夹具，不需要 App bundle。私有谱不复制进包、Release 资源或外部服务。

从仓库根目录执行完整独立验收；以下本地数据路径可替换为具有相同冻结输入的目录。普通回归可不设置 opt-in，但不能据此宣称所有 58 个定义均已执行。配置之间分别记录源码身份、实际执行／跳过数和退出状态。

```sh
NOTATION_SEMANTIC_RED=1 NOTATION_REFERENCE_PROBE=1 NOTATION_REFERENCE_SWEEP=1 NOTATION_FROZEN_SCORE_DIRECTORY="$PWD/Resources/Music" swift test --package-path Packages/HappyPianistCore --scratch-path /Volumes/CRH/HappyPianist-NotationBuilds/p1-golden-macos-20261214/live --jobs 2
NOTATION_SEMANTIC_RED=1 NOTATION_REFERENCE_PROBE=1 NOTATION_REFERENCE_SWEEP=1 NOTATION_FROZEN_SCORE_DIRECTORY="$PWD/Resources/Music" swift test --package-path Packages/HappyPianistCore --scratch-path /Volumes/CRH/HappyPianist-NotationBuilds/p1-golden-macos-20261214/live --configuration release --jobs 2
```

原 visionOS 标准图断言和包含真实 `RecitalMIDISequenceBuilder` 的 `notationRealScoreBaseline()` 继续留在 Host。后者保留 `TEST_RUNNER_NOTATION_BASELINE_PROBE=1`，验证五首冻结曲目、两种演奏模式的 40 组指纹；二者交 R1 原平台复验，本 Feature 不运行 App 或 Simulator。逐测试迁移保全与实际回执见[本地迁移记录](../.github/features/piano-notation-engine/research/host-visual-migration-candidate/verification.md)。

独立记谱视觉回归覆盖矩形与音簇的实心／空心、括号、透明度和共享播放高亮，在三种视口及明暗主题核对实际墨迹；Core 检查书写和弦内共享边界、混合样式避碰、反复身份和演奏不变性。命名音簇回归核对 40 个规范名称及字体边界、8 类完整片段组、固定音程匹配、源成员和组合高亮。独立记谱视觉回归包含 `notationExplicitHeadAndAccidentalColorsPreserveInkAndPlaybackHighlight()`，以三种视口及明暗主题核对符头／临时记号独立 RGB/ARGB 墨迹、透明度、非法值回退及播放高亮；Core 验证反复展开时源样式、演奏和几何不变性。`notationExtendedHeadsAndCanonicalNamesRenderActualInk()`，验证十种扩展标准符头的时值／填充及 158 种独立命名符头的三视口实际墨迹、等价名称、无符头控制和演奏不变性；Core 验证反复及未知名称诊断，PianoNotation 验证全部时值与填充组合映射。独立记谱视觉回归还包含 `notationLegalNoteSymbolsAreNotOmitted()`，核对菱形符头、四分之一音临时记号、提示记号括号及填充／括号组合的投影与实际绘制。独立 MusicXML 验证八种格式编码组合、分谱及反复展开的源属性，PianoNotation 验证符号映射和共享包围几何。 延长记号的 `notationFermataSourceRuleChangesPixels(_:)` 与 `notationEveryFermataShapeAndOrientationUsesDistinctInkAndStablePlayback()` 核对两条原 Red、八类形状/两种朝向/三种视口、源附着、隐藏和异常记号及演奏不变性。 `notationCommonOrnamentsRetainWrittenIdentityAndVisibleInkWithoutChangingPlayback()` 核对常用八类局部装饰音的原谱身份、上下位置、三种视口、隐藏、反复与演奏不变性。 `notationRestDisplayPositionChangesVisibleInkWithoutSoundingPitch()` 核对原休止位置 Red、三种视口及演奏不变性；Core 集成覆盖七音级、十个八度与三种谱号的 210 组位置及反复后整小节休止附着。`notationGraceSlashUsesActualStemDirectionWithoutInventingDuration()` 核对倚音斜杠原 Red、上下符干、独立／连杠及三种视口；Core 集成核对反复后的源身份、隐藏音符、无符干及未标记倚音。`notationCueSizeIsIndependentOfCueSilence()` 核对显式／缺省尺寸等价、提示音与发声音的尺寸差异、倚音及休止三种视口的实际墨迹；MusicXML 覆盖八种导入组合与反复，Core 验证 cue 静音、乐器选择、演奏时序和装饰音隔离，PianoNotation 验证混合尺寸和弦共享符干。`notationTupletDisplayIsIndependentOfPerformedRatio()` 核对原比例 Red、隐藏数字、显式比例与单位、附点、直／曲括号的三视口墨迹；Core 验证反复后的原谱身份及演奏比例独立，PianoNotation 核对 9 种数字／时值显示组合和 14 种时值字形。 `notationNestedTupletsPreserveOuterAndInnerLayersAcrossOccurrences()` 核对同侧嵌套、异侧及隐藏外层在两次反复和三种视口的墨迹；Core 验证层级与书写编号、裁切及演奏无关，PianoNotation 核对多层、同端点顺序、交叉区间及无墨迹标记。`notationNonArpeggiateBracketsPreserveWrittenEndpoints()` 核对原非琶音 Red、同谱表及跨谱表三种视口；Core 验证同编号复用、孤端诊断、隐藏、反复身份及演奏不变性。`notationFingeringSubstitutionAndAlternateMarksUseVisibleInk()` 核对替换、备选和隐藏指法的三视口实际墨迹；Core 与 PianoNotation 验证书写属性、源顺序、异侧标记及反复身份。`notationFeatheredBeamsPreserveWrittenFanAndTiming()` 核对多级符杠展开、收拢、转向、恢复平行及单级不虚构墨迹；Core 验证完整组与裁切间距、反复及演奏独立，PianoNotation 核对物理跨度和方向组合。`notationCrossMeasureBeamOccurrencesKeepHiddenFanAndContinuousInk()` 验证跨小节、跨谱表、隐藏首成员与整段反复，三视口分别对比无 fan 及人为断组控制；MusicCore 核对连续、重复、跳转、截断、同一和弦成员及静态谱面。 `notationSingleTremolosRetainStrokeCountAndUnmeasuredGlyphs()` 核对 0–8 道斜杠、上下符干、无定量、隐藏、连杠、无符干与反复的三视口实际墨迹；MusicCore 与 PianoNotation 验证 21 种合法字形、斜杠数量与和弦来源身份。 `notationDoubleTremolosPreserveDetachedStrokesAcrossWrittenOccurrences()` 核对双音震音 0–8 道、五种时值/符干组合、跨谱表/反复及隐藏控制的三视口实际墨迹；MusicCore 验证源端点配对及截断诊断，PianoNotation 验证墨迹间距、坡度、符干延伸与裁剪一致性。

文本符头由 `notationNoteheadTextRendersNativeLetterAndAccidentalInk()` 核对四分／二分音符、三种视口、明暗主题、文字变化、独立颜色、透明度和播放高亮；Core 核对两次反复的短／长标签、实际墨迹边界和演奏不变性，PianoNotation 核对原生字形度量。MusicXML 的八种导入组合保留文字顺序和全部源属性。`notationTextHeadTypographyUsesWrittenLinesAndEnclosures()` 验证 24 种换行、对齐、行距、旋转及包围形状控制，在三种视口、明暗主题下生成 144 张不同条件的实际画面；Core 验证 14 种包围形状跨反复的源属性、墨迹与演奏不变性。PianoNotation 验证实际路径及对齐锚点；`notationNamedAccidentalTextUsesEveryCanonicalGlyph()` 将全部 491 个有效 SMuFL 1.3 命名变音符与实际字体码点逐一进行像素对照，七类代表符号补充三视口及明暗主题，未知名称和四个保留名称明确省略并诊断。细笔画以蓝绿通道差及保持几何的透明对照确认实际墨迹；不把像素非零视为小字号专业可读性通过。MusicCore 校验规范身份，PianoNotation 校验实际轮廓，Core 核对反复、诊断及演奏不变性。`notationTextPositionsUseGlobalTenthsAndWrittenAnchors()` 验证 10 种绝对／相对位置、对齐及远离符头的文字控制，覆盖四种符头尺寸、三种视口及明暗主题；20 张实际 PNG 的有色文字像素边界与测量墨迹一致。Core 校验跨谱表、反复、全局单位、稳定画布高度及演奏不变性；`notationClusterTextKeepsOneBodyAndAllWrittenLabels()` 核对五类共享音簇、单成员／全成员标签、透明度和任一成员高亮，在三种视口和明暗主题实际绘制 210 次；Core 核对反复、共同边界及成员位置，PianoNotation 核对八族组合字形的实际重叠轮廓。`notationTextFontSizesSurviveNativeHeadFitting()` 验证 11 种默认、数值及 CSS 字号控制在四种符头尺寸、三视口、明暗主题中的实际比例与画面（264 次）；Core 核对混合字号、共享音簇与反复后的比例及演奏不变性。全谱物理缩放、其余格式和专业可读性另行核销。

奏法记号由 `writtenArticulationsAndPausesSurviveRepeatsPlacementAndHiddenControl()` 核对书写身份、位置、隐藏与反复；`notationArticulationsAndPausesKeepTheirWrittenShapesAndVisibleInk()` 核对 22 种源声明、上/下位置、上下符干、休止符附着、三种视口的实际墨迹与隐藏对照。MusicCore 独立核对字形语义及合法枚举，MusicXML 核对 partwise/timewise、原始属性、局部源身份及反复。

扩展局部装饰音由 `notationExtendedPointOrnamentsUseExactMeasuredGlyphsAndVisibility()` 核对标准长波音、历史装饰音与显式 SMuFL 声明的 40 种真实字形、上下位置、同侧符干净空、三种视口及隐藏对照；Core 验证源属性、反复身份、未知名称诊断和演奏不变性。普通字形与辅助记号组合复用相同墨迹边界。 `notationCompoundOrnamentsPreserveEveryModifierAndDelayedPositionInActualInk()` 覆盖 36 种波音前后缀／长短／方向组合及 8 种回旋音斜线／延迟／方向组合的三视口墨迹、隐藏对照和延迟位置；MusicCore 验证书写形状与时序，PianoNotation 核对组合笔画实际步进和反射边界，Core 验证反复中的归属和演奏不变性。

跨音连接线由 `noteLinesPreserveEndpointsAndPlaybackAcrossRepeats()` 核对源端点、编号、跨谱表、反复和裁切；`notationNoteLinesRenderExactWrittenStylesAndWiggleGlyphs()` 覆盖三类连接线、四种线型、84 种多段线字形、上下位置、实际墨迹净空及三视口隐藏对照，独立 MusicCore 与 MusicXML 测试验证源属性、端点诊断及导入格式组合。

辅助临时记号由 `writtenAccidentalMarksKeepOrnamentAndStandaloneSourceFacts()` 核对具体装饰音归属、独立声明、隐藏、反复与演奏不变性；`notationWrittenAccidentalMarksUseOwnedGlyphInkAndVisibility()` 验证 40 种标准字形、上下位置、三种视口、显式尺寸、括号组合及音符／休止符墨迹。独立 MusicXML 测试覆盖八种导入组合及跨组孤端，PianoNotation 复用实际字体边界验证组合几何。 `notationNamedAccidentalsUseSharedInkOutsideTheHead()` 覆盖 491 个有效 SMuFL 命名普通及辅助临时记号、显式名称优先、两主题三视口的七类代表字形及包围／透明度／省略对照；独立包逐个核对 Bravura 边界，Core 核对反复中的身份、非法名称诊断与演奏不变性。

`notationPointMarksUseIndependentWrittenColorsAndAlpha()` 覆盖八类点状记号、音符／休止、上下位置、三视口、明暗主题及五种颜色／透明度控制（960 次绘制），另有 18 次装饰音与辅助记号独立颜色绘制。Core 验证反复展开后的源颜色、几何与演奏不变性；MusicCore 保留辅助临时记号的原始颜色值。

`notationPointPositionsUseWrittenOriginsAndActualInk()` 覆盖九类点状记号、双谱表、上下方、音符／休止、三视口、明暗主题及四种定位控制（1,728 次绘制）；Core 核对反复后的源位置、错列和弦成员、四种符头尺寸、远端记号可见性和画布高度稳定。显式 X/Y 使用全局 tenths；附属变音记号以装饰音自身为原点。

`notationPointFontSizesUseMeasuredInk()` 核对九类点状记号的十种数值／CSS 字号、自动与显式定位、三种视口及明暗主题；Core 核对全部双谱表／上下／音符休止组合的缩放、反复身份、绝对锚点及演奏不变性。符头文字沿用同一字号比例解析。

独立记谱视觉回归包含 `notationExtremeWedgesRetainSourceIdentityAndVisibleInk()`，核对同号跨声部、continue 端点及实际墨迹；`notationDalSegnoKeepsOrphanEndpointsWithoutInventingInkOrVelocity()` 通过真实准备链验证跳转后孤立端点、力度与三种视口下的绘制；`notationMalformedWedgeAppearanceKeepsSourceFactsButUsesSafeNativeGeometry()` 核对异常源样式、书写／反复展开模式、三种视口的原生几何与不变的演奏事实。使用 `swift test --package-path Packages/HappyPianistCore --filter '<测试函数名>'` 选择独立入口，并按[运行入口](#运行入口)核对实际执行数。两版萨蒂使用同字节冻结测试资源；专业 MXL 和原创夹具均见 [ReferenceScores](../Packages/HappyPianistCore/Sources/HappyPianistTestFixtures/Resources/Fixtures/NotationFidelity/ReferenceScores/README.md)。独立制谱引擎仅作离线对照。实际退出状态、source/control 画面哈希和 XSD 校验结果存 Feature 的本地 research；不提交私有曲谱、派生画面或外部引擎。候选符头重叠不代表所有记号碰撞，布局计时不代表连续帧率；全包并发回归中的 `prepare_ms` 还包含 MainActor 恢复排队，不作为独立准备耗时。独立性能须在最终源码中按同环境、顺序调用核销；真实交互与专业视觉仍单独验收。

### 纸面栅格的迁移对照

纸面与滚动谱使用同一 Canvas 几何。纸面通过原生 `ImageRenderer.render` 直接绘入固定 2×、不透明 sRGB 8-bit RGBX 位图，避免系统默认中间表面使同输入产生有效 RGB 取整差异。重复绘制、隐藏连线、显示文字和小节编号控制须保持完整原始像素一致；有格式及 ICC 检查的夹具继续严格核对。旧 ±1 RGB 临时容差已退役。

精确像素对照须固定 OS、Xcode／Swift、架构、依赖锁、字体、输入和实际调用顺序；保留环境与源文件身份。
本节的“冷／热”只指同一测试进程的首次／后续调用，不表示清空系统字体或 GPU 缓存。

1. 每个受控运行使用新测试进程，显式关闭并行；SwiftPM 使用 `--no-parallel`，不从帮助中的默认值推断 Swift Testing 已串行。
2. 对已有三轮冻结基线的 words／partwise 最小反例，每轮先按 plain、inherited、explicit 绘制 viewport，再按同序绘制 paper；连续三轮全部记录，保留首轮结果。
3. 按角色、XML SHA、进程首次／后续、轮次、样式和页码对齐迁移前后结果，精确比较完整原始 buffer、规范 RGBA 哈希及已计算几何；解释新增差异时保留原 buffer 并逐字定位。相同 issue 数或差异像素数不证明内容等价。
4. 原断言与原 Red 单独保留，同时核对首轮反例、后续结果和正常功能；默认并发与明确串行回执分别记录。不得用预热后丢弃、固定等待、重试只取绿值、容差、遮罩或规范化掩盖有效 RGB 差异。

迁移前的 glissando、tuplet、noteheadText 历史记录仅冻结实际 RGB 差异，未各自完成相同的三轮与几何专项；完整 suite 仍按其冻结调用顺序比较，新增专项由具体差异或迁移风险驱动。
环境或框架改变时，在同一新环境同时重跑迁移前后版本，不单边重置 golden。隔离诊断目标不能代替未插桩的正式测试或完整 Core 验收。

## 独立原生 UI 测试

在 Xcode 选择共享 `HappyPianistAVPUITests` scheme，使用专用 visionOS 27.2 Simulator 执行 Test（⌘U）。
也可在仓库根运行：

```sh
make test:simulator SCHEME=HappyPianistAVPUITests \
  SIMULATOR_ID=<test-device-udid> \
  SIMULATOR_RESULT_BUNDLE=.build/TestResults/HappyPianistAVPUITests.xcresult
```

必须选择测试专用设备，避免改变日常使用的曲库选择、窗口恢复状态。
测试沿真实曲库入口执行，使用稳定 Accessibility Identifier 和系统点击，不设固定屏幕坐标、不注入虚假的演出状态。
内置共同基准为 Gymnopédie n° 1，无需手动复制音频（见[资源配置](configuration.md#r1-欣赏资源)）。
无归档夹具须以实际源 SHA 与打包 catalog 确认没有匹配归档，再直接按稳定身份选择；不能以“不是 Satie”或相邻曲目推断，不为找夹具遍历全库或触及保留曲 La candeur。私有曲谱不提交到 Git。
曲谱身份、归档数据、88 键实际材质与连续动作、布局组合仍在 Host／package tests 验证；
欣赏 XCUITest 覆盖已退役诊断菜单不可见、删除确认及取消后舞台恢复、三维预览入口、退役入口不可见、上一首／下一首选曲及边界、删除的黑胶与音频入口及冗余控件不可见、连续进出、快速关闭再进入、重启、尺寸、播放／暂停／继续、进度推进、乐谱、琴键提示、自然结束／重播，以及关闭后返回曲库换曲。
舞台生命周期专项 `RecitalStageHandoffTests` 使用实际打包钢琴、人物、两首音乐归档和已有本地研究动作（若存在），核对实体对象身份、谱纸保留、琴键和人物静止状态恢复、旧窗口回调隔离以及最终释放；与 Roamer 实际窗口切换及默认／真实尺寸下 Ornament 可操作性检查分开验收。
主面板直接提供原生 SwiftUI 控件，尺寸切换后确认实际比例。进度测试核对实际时钟和非零定位结果。
visionOS 27.2 的[本轮单次 Slider 诊断](../.github/features/architecture-refactoring/research/p1-phase-audit/native-slider-independent.json)在 `isHittable=true` 时，唯一 `adjust(.6)` 因系统最小／最大端点均为 `(0,0)` 而合成失败；有效 xcresult 为 1 test／1 failure，未到实际 seek、after 或后续播放恢复。该 Red 不证明真实用户手势失败；原版真实 seek 及暂停／继续／关闭恢复按 [P1 前置门](../.github/features/architecture-refactoring/plan-p1.md#p1-t1)补验。
测试区分音频与乐谱预览和完整人物演出，音频通过不证明手指动作已经通过。
实际三维渲染、真实世界米制尺寸、完整演奏和真机仍须独立验收。

### 用户曲库导入与删除

删除确认必须使用通过产品原有导入 UI 创建的真实测试条目，内置 Petzold 等曲目不能替代。
现有 `testDeleteConfirmationHidesStageAndCancels` 只检查确认弹窗、取消后的预览恢复与选曲保持，不执行删除；它仍沿 next 遍历全库，在改为直接选择已核对的导入项前不运行该入口。
补验在专用设备的真实文件提供方准备一个可丢弃的合法固定 MusicXML，通过原有文件选择器导入并直接选择该条目，核对删除确认时舞台隐藏、取消后恢复、实际删除及重启后的谱文件／index 一致性；不操作真实用户资料，不预置假 index 条目。
Core `LibraryTests` 的导入、事务、删除与恢复，以及 Host `RecitalArchiveIntegrationTests` 的归档、请求和窗口 owner 仅提供相应底层证据，不能替代这条 UI 链。
`RecitalNativeImportContractTests` 验证人物／几何资产导入，不是曲谱文件选择器。架构迁移的补验期限由 [P1 计划](../.github/features/architecture-refactoring/plan-p1.md#p1-t1)约束。

## 最大可行覆盖

实现前先找真实触发条件、失效不变量、调用链和最终副作用。
可自动复现的缺陷先证明 Red，再证明 Green、清除被替代路径并检查其它共享根因入口。

必须尽可能核销受影响功能全部适用且可安全执行的环境、条件、异常和极端情况及组合，
而不是只验证代表性用例。先列出维度和取值，再执行：

| 维度 | 适用条件示例 |
| --- | --- |
| 环境与配置 | 当前 visionOS 27.2、SDK、Simulator/真机、权限拒绝/撤销、设置与输出设备。 |
| 数据与规模 | 合法/损坏/缺失/冲突谱面、特殊文件名、复调、密集和弦、长曲、资源缺失。 |
| 状态与恢复 | 首次与已有数据、保存失败、暂停/seek/结束、断线/重连、取消/重试、前后台。 |
| 时序与空间 | 并发、乱序、切换曲目、手部丢失、实际帧时间、坐标、遮挡、资源释放。 |

有限组合尽量完整遍历；组合规模过大时先覆盖每一取值及所有边界、已知失败和极端条件，
再尽可能扩大多因素组合。每个未执行的适用场景单独记录原因、影响、替代证据、补验和是否阻塞交付。
使用授权夹具、临时存储与隔离环境，不拿真实用户数据做破坏性测试。
保留完整命令退出状态、实际结果和后置检查，不因 CI 绿或 build-for-testing 成功宣称完成。

## 证据选择与录像

浏览器与原生采用同一原则：选择能证明实际结果、成本最低的证据，而不是按平台默认录屏。
这不减少最大可行测试覆盖，也不以截图代替需要连续观察的行为。

| 验证内容 | 主要证据 |
| --- | --- |
| 人物、材质、灯光与空间外观 | 实际渲染的全景及必要多角度截图、像素比较。 |
| 界面布局与可操作性 | 实际截图、AX、操作前后状态。 |
| 指法、碰撞、触键与动作约束 | 数值测试、真实几何及必要时间区间的测量。 |
| 内存、GPU 与性能 | 同条件性能采样、必要 trace 及其分析结果。 |
| 连续动作、手势、动画和音画同步 | 结构化时序证据，必要时录制足以覆盖目标行为的短片。 |
| R1 完整演出最终验收 | 同版真实曲目的完整音画录像、定量验证及独立观感／听评。 |

使用 Roamer 检查 Simulator 时，先准备实际场景并确定需要观察的操作，再录制必要的时间区间。
欣赏多视角验收使用下方 [Roamer 取景与录制](#roamer-取景与录制)，只改变观察者头部位姿，不旋转 App 舞台。可重复的取景、取证及业务断言维护在测试代码中。
不为静态渲染探针、常规布局检查或每个中间候选反复录制整曲；加载、退出等状态只有本身需要连续验收时才纳入录像。
专项交互式录像使用 `roamer record`，可重复的空间测试使用 `RoamerAutomation`；按实际片段选择采集时长，不能为减小文件漏掉目标行为。
性能测试优先在不录制时采样；若录像与测量必须同时进行，记录采集开销及条件，不能用视频帧率冒充 GPU 帧时间。

完整演出及已发生的关键动态故障保留足够的原始证据；其余历史研究优先长期保存结论、版本、命令、关键截图和数值结果。
按需保留足以复查的媒体与 trace，不重复归档可重建输出、原始视频和同源合成视频。
清理前核对已有证据和当前消费者，不删除活跃实验、冻结输入、尚需诊断或复验的原件。

### Roamer 取景与录制

R1 不增加 App 内相机控件。使用已启动的专用 visionOS 27.2 Simulator，
在同级目录准备包含 `RoamerAutomation` 和 `roamer test` 的 `../Roamer` 源码仓库（v0.4.0 或匹配的开发版本）。
测试启动器需要 Python 3，录制验证还需要 ffmpeg 与 ffprobe。

```sh
UDID="YOUR-SIMULATOR-UDID"
bash Tools/Testing/test-roamer.sh "$UDID" viewpoints
bash Tools/Testing/test-roamer.sh "$UDID" recording
bash Tools/Testing/test-roamer.sh "$UDID" spatial
bash Tools/Testing/test-roamer.sh "$UDID" notation
```

[启动器](../Tools/Testing/test-roamer.sh)从同一源码构建 CLI 与 Swift Package，并调用 `roamer test` 选择测试、
检查统一退出状态与导出附件。宿主与会话由 Roamer 管理；默认使用同级工作区。
设置环境变量 `ROAMER_TEST_REVISION` 为同级 Roamer 仓库中可解析的 commit，
可在隔离工程验证固定版本依赖与同版宿主，不修改主工程或原有依赖锁。
本地提交不等于已发布版本。
启动器在 `$out/build-provenance.json` 保存结束时实际可读的 App／测试 SwiftFileList、源文件、工具与产物 SHA，
包含 App 内资源；采集时点和缺失／读取错误独立记录，复用 DerivedData 不等于本轮重新生成或源码持续冻结。
主测试真实退出仍在 `run.exit`；失败时也保存可观察产物，采集失败另见 `build-provenance.exit`，不覆盖原测试退出。

独立 `HappyPianistRoamerTests.xcodeproj` 复用主工程的 App target 与 UI 测试源，
只有该工程的测试 target 依赖 Roamer；普通 XCTest 和正式 App 不引入它。
默认工程共用主工程的 `Package.resolved`。
通用 API、版本选择、会话生命周期及恢复规则见 Roamer 仓库的
`docs/features/automation.md`，不在本项目重复维护。

| 模式 | 预定检查范围 |
| --- | --- |
| `viewpoints`（默认） | Gymnopédie n° 1 的 100% 舞台，按 fullStage／hands／overhead／pedals 四个参考位姿采图；逐图另验目标部位，相机恢复与原生播放控制分别核对。 |
| `recording` | 四个视角各录制 12 秒，实际音源对齐后共同覆盖曲目 16–24 秒。 |
| `spatial` | 从实际画面定位并拖动进度条，独立核对 XCTest 时钟与 AX，采集舞台／钢琴 Scene，恢复相机后通过 AX Press 播放，再由 XCTest 暂停和退出。 |
| `notation` | 真实曲库打开参考欣赏谱面、播放跟随及关闭；LibraryOffers 的曲库入口限制按普通 UI 的实际执行单独计数。 |

### 取景与证据

[RecitalUITests.swift](../HappyPianistAVPUITests/RecitalUITests.swift) 的 `Viewpoint`
是参考位姿的唯一维护位置。不同设备、窗口位置、重新打开 Volume、尺寸或朝向变化后必须重新校准。
先启动播放，再设置位姿；录制期间不操作相机，切换视角时重新截图，整次操作结束后交还相机。
四个视点名称只标识采集位姿；逐图核对琴、人物及控件的整体范围、双手与键面、俯视下双手、脚与踏板，具体裁切和遮挡分别记录。XCTest 单项通过不能替代四类语义取景验收，谱面跟随／关闭通过也不证明整页处于视野。
空间用例逐项记录实际到达的像素定位、进度拖动、Scene 捕获、SDK 输入和相机交还；定位零候选时，保留原图、ROI 与失败，不猜点或放宽阈值掩盖缺口。未到达的后续步骤不计通过。
结果包缺 Info.plist 或无法读取时，保留原工具错误，以完整日志的 completed-case／totals 标明执行事实，不补造 xcresult 叶节点，也不把独立 transport 错误归为未执行的产品交互失败。必要补验的迁移前置门见 [P1 计划](../.github/features/architecture-refactoring/plan-p1.md#p1-t1)。

每次运行的 `.build/TestResults/roamer.*/` 保存版本、日志和退出状态；
`run/test.xcresult` 是 XCTest 报告，`run/attachments/` 是导出的原始附件，
`run/artifacts/<UUID>/` 保存结构化取证及录制文件。
独立 Scheme 使用系统截图而非自动录像，避免同时启动两套硬件编码器。
录制验证由 [verify-roamer-recordings.py](../Tools/Testing/verify-roamer-recordings.py) 负责，
从专用模拟器复制本次原生生成并完整发布的 CAF，校验完整解码、原始时间戳、PCM 逐样本一致性、演奏计划及音源 SHA-256，
并在 `alignment.json` 记录各录像对应同一乐段的实际时间范围及相关度。
搜索网格不是物理音画同步误差保证；不裁剪或重编码原始证据。

专项手动研究仍使用 Roamer CLI，并以实际版本帮助选择录制配置。
必须检查实际取景、完整音画、失败回执和恢复后的业务状态。
测试通过不等于视觉或演奏质量通过，踏板取景也不代表脚部轨迹已求解。
活跃证据放在 `.build/`，长期必要原件归入对应 Feature 的 `research/`。

## 重点验证路径

自动化优先放在能够证明真实副作用的最低层；完整 UI 测试只覆盖必须经过 App、系统焦点、权限或设备的行为。
改动性能、空间渲染或资源生命周期时，同一设备、配置和操作下对比响应、帧时间、空闲、峰值与关闭后稳定内存，
确认泄漏和资源回收；不以一次测量冒充长期预算。

- 曲谱导入事务、冲突与恢复，MusicXML parser 到 PreparedWrittenScore / PreparedScorePerformance、14 种标准 written note type、
  typed failure、source/performed identity、measure spans 与各投影一致性。
- 欣赏播放、研究片段范围、定位、暂停、重播与中断；实际时钟、琴键、高亮、指法和动作一致，
  音频资源释放、无残留发声。
- 3D 资产加载、实体尺度与坐标、空间手势、进入/退出及资源释放。

### 原生性能采样

visionOS 27.2 的 RealityKit Trace 先用 `xcrun xctrace list devices` 核对实际唯一设备显示名、UDID 与 runtime，
再绑定本次新进程的 PID、启动时间和已安装 App 的二进制身份。
本项目的 Xcode 27.2 环境已验证使用显示名选择设备；UDID 选择曾导致 attach 失败，
Apple 另记录了同类问题：[Xcode 27.3 RC 已修复问题 191118993 / FB25339861](https://developer.apple.com/documentation/xcode-release-notes/xcode-27_3-release-notes)。
将下列变量填写为已核实的实际值；每次使用全新的输出路径：

```sh
xcrun xctrace record --template "RealityKit Trace" \
  --device "$trace_device_name" --attach "$trace_app_pid" \
  --time-limit 30s --output "$trace_output"
xcrun xctrace export --input "$trace_output" --toc
```

比较前固定输入、构建配置、显示状态、取景和播放起点，停止并行构建或分析负载；
记录实际输入、trace 起止及可比乐段，工具返回时间不等于精确音乐时刻。
从真实 TOC 核对设备、目标进程与时间范围，按导出表的 schema 和 ID/ref 解析实际 Process、Frame；
各类 RealityKit 指标分别报告分布、尖峰及对应帧。RealityKit Frames 属于 render server 的帧记录，
App System Times 属于应用内部子系统开销；二者分别解读，不能求和或把全局帧表当 App FPS。
RSS 只报告同一 trace 区间内的定时采样及采样最大值，不作为完整生涯峰值或无泄漏证明。
模拟器帧时仅作同环境观察，不能代替真机帧时与功耗验收，见 Apple [visionOS 性能分析](https://developer.apple.com/documentation/visionos/analyzing-the-performance-of-your-visionos-app)。
每次运行是一项观察，保留全部运行次序和差异；具体固定入口、失败及原表见
[架构最终验收原生回执](../.github/features/architecture-refactoring/research/p5-final-validation/native-01/README.md)。

### 原生 R1 欣赏

当前按 [Roadmap](roadmap.md) 固定 Rain 和钢琴，优先验证真实短段、萨蒂整曲及同人物多曲目泛化。
T18–T20 的历史装配、音乐及回放证据不能代替当前 Rain 的动态动作验收；不要求第二人物或多算法比较才能跑通首个闭环。

共享 `RecitalAssetsTests.RecitalStageConfigurationTests` 只验证配置值、物理身份、路径、显示参数及研究／分发边界。
`HappyPianistAVPTests.RecitalStageConfigurationTests` 验证实际文件解析、损坏后恢复、原生骨架装配、取消及标定身份失配拒绝；
`RecitalFoundationTests.configuredScaleAndYawKeepActualPreviewAndLifeSizeMeasurementsHonest()` 另外在真实人物和琴实体上核对
0.5／1 配置比例、yaw、普通预览、1:1 和受限尺寸的实际包围范围。它们均不证明像素中的人物或手指可见。
按[配置](configuration.md#r1-欣赏资源)构建 Rain 舞台；通过 Roamer 从真实曲库进入欣赏 Volume，
观察完整人物和钢琴、实际缩放标签及关闭恢复。Release 单独检查不含本地研究资产。

多曲目通过同一归档／时钟入口验收。`RecitalCorpusTests` 逐曲核对音乐事实、谱面、完整音频及原生播放器控制；
`RecitalFoundationTests.configuredMusicMovesActualKeysAtTheSampleClockAndReleasesItsStage()` 使用参考曲，在真实原生模型上核对
首击、持音、松键、踏板／制音器与实体释放，不能把它当作五曲全部控制已验证。
没有人物动作时，人物保持静态，琴键、制音器和踏板仍由同一音频样本位置驱动。
每首另从 App 实际操作播放、暂停、进度拖动、重播、关闭后切曲与重开，纯值测试不能替代这些入口。

`GrandPianoTests` 直接绑定实际打包钢琴，检查全部 88 键的独立／组合运动、69 制音器与踏板的共同作用、复位及原实体身份。
键面位置使用资产中的静止／满键深触点及其圆弧中点对照；缺节点、机构矩阵错配和三个欣赏错误映射入口分别验证。
坏几何只修改临时副本并同步 SHA，确保到达几何校验；JSON、文件身份和原生捕获错误保留各自语义。

独立钢琴消费者只编译两份生产源码和一个直线验证入口，不链接 Recital、产品包或 App。先按[Mac 构建入口](configuration.md#mac-recital)产生实际 App；其它 DerivedData 路径须改为对应的已构建资源目录：

```sh
piano_stage_resources="$PWD/.build/mac-recital-lab/Build/Products/Debug/HappyPianistMac.app/Contents/Resources/R1Stage.bundle"
mkdir -p .build/piano-stage
xcrun swiftc -swift-version 6 -parse-as-library -target arm64-apple-macos27.2 \
  -sdk "$(xcrun --sdk macosx --show-sdk-path)" \
  Shared/PianoStage/PianoGeometry.swift Shared/PianoStage/GrandPiano.swift \
  Tools/Build/test-piano-stage.swift -o .build/piano-stage/consumer
.build/piano-stage/consumer "$piano_stage_resources/Models/Piano/piano.usdz" \
  "$piano_stage_resources/Piano/piano-geometry.json"
```

此入口真实加载、绑定、驱动并复位钢琴；完整机构和异常组合仍由 Host 专项检查。它不验证人物、窗口或完整演出。

`RecitalNoteBeamsTests` 检查 88 键落点、重复音、短段边界、偏好与舞台交接。
两端首次进入应无光柱；开启后核对左右手颜色、击弦和松键，暂停／跳转时与琴键同拍，尾声和换曲不残留。
重启应恢复开关；Vision Pro 另核对与琴键提示互不影响。

研究片段须固定曲谱、演奏计划、人物、钢琴、原动作及有证据的标定身份，界面显示实际时间区间。
研究版本先按清单过滤曲谱、计划、演奏与物理身份，再校验所选文件和全部帧。其它曲目、异版计划与不同舞台的动作不出现于菜单；损坏或清单与真实动作不符的版本拒绝加载。切换版本须验证暂停、同时间定位、片段范围、复用音频与原生实体重建；切回「仅音乐与琴键」恢复完整播放区间。
`RecitalAudioPlayerTests` 验证非零起点、48／44.1 kHz 样本边界、自然结束、重播、旧回调与音路重建；
播放器只调度片段范围内的真实源样本，不能仅缩短界面时长而继续播放范围外声音。
`RecitalFoundationTests.staticStageDoesNotPublishUnverifiedResearchMotion()` 验证默认静态舞台不提供未验收动作。
研究动作复用正式姿态发布与采样，不能作为 `RecitalCompleteMotion` 或解除其完整动作质量门。
最终仍需 Roamer 全景和手键近景实际连续画面、必要音画证据及关闭后重开；
未达到最低可见要求时保留具体失败，不把骨架、静止模型或局部数值成功写成可观看 Demo。

取得 Rain 同版可信动态绑定后，从[乐曲资源](../Resources/Music/README.md#研究动作版本)注册真实候选并构建 Debug App；用 Roamer 从曲库进入欣赏，核对实际动作、暂停／定位、切回仅音乐、关闭与重开。存在第二个真实候选时再核对版本菜单和切换，不为验收菜单另外制造算法。其它曲目不得显示本曲的候选。无本地候选的 Debug 与 Release 均应正常播放音乐。研究时优先直接观察实际 App；无需为版本选择录制视频。原生运动质量的完整判据独立于工程回放。

以下完整 R1 质量门保留：
八度、轮指、跨指、持音时另一指触键、和弦、远距离换位分别覆盖左右手、黑白键、首击／末次释放及支持速度边界；
检查实际皮肤接触、相邻键／指间碰撞、腕臂姿态和帧间连续性，不能以离散指法成立代替可执行动作。
原生 IK、碰撞和物理与既有算法必须使用相同资产、输入、初始姿态和实际片段，
报告可达性、残差、失败分类、运行成本及真实画面；自研约束另核对实际梯度与物理尺度，
不要求原生框架暴露未提供的内部求解信息。平台功能存在不算对照完成。
换路线或资产时复验受影响的全部条件，不继承旧接受标志；不为获得通过而降低合理质量标准。

`RecitalArchiveTests` 覆盖归档路径、大小、文件身份与缺失资源；`RecitalArchiveIntegrationTests`
通过真实 MusicXML 准备链验证计划、物理演奏、谱面属性与延长记号后的尾休止边界，并验证取消换曲和连续关闭。
请求回归使用实际 `LiveAppGraph` 接线，在受控 resolver 处覆盖同请求重试、跨请求迟到成功／失败、新请求仍加载／已完成及关闭重开后的旧退出；
另在既有 `ScorePreparationServiceProtocol.preparePerformanceSource` 的真实入口设门，确认准备已经进入后再替换或关闭，并核对恢复与最终清理。
resolver 时序测试不代表 catalog 迟到覆盖；实际 catalog 错误及同请求恢复另行验证，等待后的所有权检查仍须源码复核。
返回命令的同步重入 callback 是可控边界反例，不代表当前产品已出现该事件。Host 状态与队列断言不能替代真实窗口交接、音画及实体释放。
`RecitalReferenceTests` 使用真实同源计划和 YDP SF2 原生渲染，检查一秒准备段、真实起音与输出格式；`RecitalAudioPlayerTests` 使用实际音频文件及原生 AVAudioEngine 验证常速样本位置、暂停、跳转、尾音、自然结束与关闭。
播放器专项覆盖仅加载、静止 seek、暂停、曲终、重播及关闭前后的图所有权；真实 `engine.stop()` 后仍保留最后有效样本对，另行停止节点不能误报 EOF，播放中 seek 后的当前图通知仍须有效。
暂停或音频变化后的恢复使用新的输出图并从已呈现位置继续。输出启动失败用同一 SDK 打开同一失效文件得到的 NSError 核对失败阶段，停用后检查错误反馈；不能把激活失败误当文件打开失败。
路由与媒体服务重置的模拟通知只验证适配和取消边界。旧图移除订阅后再发送事件，只证明订阅已清理，不等于强制复现队列中的迟到回调；实际 engine 身份检查另经源码复核。
真实 HAL 变化须记录设备 UID、格式、可写性与原值，在改变后的硬件格式下验证原采样率 PCM 的新图恢复，并在成功及失败路径恢复原设备状态；通知注入不能替代该证据。
visionOS 27.2 Simulator 的同 Host SDK 对照中，主队列回执到达，同步／异步停用均成功，但各 3 秒窗内新生命周期通知 raw 事件为零。因此图释放与停用无错返回可验证，真实系统失活 Context 的送达仍需可用设备补验，不构造 Context 代替。
双进程原生验收分别记录 Mac 与 Simulator 的实际 PID、播放位置及交错暂停／关闭；Roamer 数字捕获只覆盖启动快照中的 Simulator 音轨，不代表 Mac 物理输出或两端混音。
源 PCM 对齐先在固定域完整搜索；需要时仅用预先固定的校准窗拟合一个全局时基，再用原留出窗验证，不逐窗重对齐后宣称播放连续。两次捕获之间的未录间隙保持未知，不能拼成连续音频证据。
本轮停图 Red→Green、HAL 恢复、持键／踏板续播、自然 EOF、双进程数字证据与仍存 SAS XPC 日志见[音频验证回执](../.github/features/architecture-refactoring/research/p4-audio/verification-01.md)；不据此宣称历史破音根因、第二物理输出设备或专业听评已经核销。
历史 Mac PCM v3 探针与实测数据保存在该功能的本地研究档案 `research/2026-12-06/native-r1/`，不属于产品运行链或额外受支持的 App 宿主。

`RecitalSpatialTests` 核对空间 schema、几何身份、机械窗口、琴键／踏板行为与过时音频时钟请求。
`RecitalMotionBindingTests` 核对源静止姿态的固定平移／缩放、普通形态插值、真实解剖父级及偏移约束、
共享采样器的弧线中点、关节层级、手侧与源 primitive 身份，以及错误端点、一个 ULP 固定通道改动和旧插值标签的拒绝。
`RecitalNativeImportContractTests` 另在默认静态 profile 下加载同版实际合同夹具，核对原生几何、全部蒙皮槽、inverse bind matrices 与姿态发布；研究 profile 的动作消费者另验。两者均不代表连续演奏已经成立。
完整动作的文件身份、帧覆盖、四个机械事件边界接触与质量门必须使用同版角色的真实动作及独立绑定重新验收；静态模型不能替代该证据。

候选接触检查可复用 `RecitalSkinSurface` 的原始面索引、权重与 POSITION 形态读取能力，
再由 `RecitalPianoContactSurface` 读取 88 键的真实原始表面和有限键帽。
`RecitalSkinSurfaceTests` 覆盖形态／蒙皮顺序、重排骨态、完整材质分区、测量坐标、非法输入及跨 actor 计算。
安装 IK 时，默认 FK 属性不能作为最终骨态；使用完整实际骨态，或先在新实体中验证 FK 回放再采样。
Rain 的固定原材料指腹与语义骨骼映射已通过同版原生小扰动核对；CPU 位置、实际 Float 写出后的表面后验与真实 GPU／连续演出分别验收。映射成立不能代替触键成功。

`RecitalStageHandoffTests` 验证同一舞台实体的曲目绑定、窗口交接、旧入口回调隔离及真正关闭后的最终释放。
默认静态配置允许候选集合为空；研究回放必须使用实际 `stage-rain-research.json` 安装结果和新生成的 Host 测试产物。
`RECITAL_HANDOFF_CANDIDATES`／`RECITAL_HANDOFF_BOUND` 记录实际加载并绑定的候选、帧数和范围；
`RECITAL_TOUCH_BOUND` 记录实际绑定后的触点帧、非空点和已启用标记数。只有候选、动作帧、选中帧触点和标记均非零，才能核销非空回放分支。
`RECITAL_REPLAY_ENV` 只记录生成与导出开关是否设置；普通回归保持这些开关全部 unset，并照常执行既有生成算法单测。
默认静态合同测试（如 `bundledRainHasNoUnverifiedDynamicContract()`）与非空研究配置分开运行；空循环、无触点的提前返回和遗留 `.xctestrun` 不能代替该证据。
必须另外验证真实空间已打开时切曲：`clearProgram` 清除旧音乐绑定、帧请求、光柱与触点，复位琴键和人物静止姿态；加载完成后在同一舞台实体绑定新曲并跟随新音频位置。
窗口交接保留实体；真正关闭且不再交接时，另行核对 `stop` 移除实体并释放模型与形态引用，不能仅凭旧 runtime 停止核销切曲。

默认 Rain 的真实模型装配、尺度、静态回放与资源释放由舞台配置和 `RecitalFoundationTests` 核对。独立合同的纯值校验、接触求解和通用形态采样回归保留。
原生关节与形态读回不能代替 GPU 输出及真实连续演出；Rain 的实际皮肤接触与 Scene 连续动作仍须验收。更换人物、rig、标定、琴几何或合同版本时，重验受影响的源绑定与写出，不沿用旧版通过结论。
从实际曲库选定曲目进入唯一欣赏 Volume，检查人物与钢琴完整可见、无建筑布景、无额外控制窗。
移动头部或 Volume，核对实际渲染和 Ornament 操作；检查原生底板与窗口拖动条可操作；验证缩略／真实大小、窗口尺寸受限、绘制余量未获准或变化时的完整显示与实际比例。真实大小时验证键面参考高度、底部余量变化、上下微调与恢复、吸附／脱离后的底面贴合；舞台整体变换不得改变人物与琴键相对姿态或播放时钟。真机拖动 Volume 靠近地面与桌面，核对系统吸附状态、实际接触及站姿／坐姿操作；未获得现实表面时不把 Volume 局部底面误报为现实地面。通过 Roamer 改变头部位姿，从全身、双手、脚部观察同一固定舞台；不因观察位置改变而重新加载模型或重置音频。
选曲匹配实际谱面字节，无同版归档时仅显示静态预览；切曲后不得残留旧曲目的动作、乐谱或音频绑定，真正关闭后的实体释放按舞台生命周期判据验收。

钢琴原生资产回归使用 Blender 执行 `Tools/Performer/tests/test_piano_asset.py`，
加 `--python-exit-code 1`；检查真实包、局部动作坐标、坐垫支持面。`Tools/Build/test-install-recital-stage.py` 检查真实默认人物和钢琴的逐字节装配、输入身份与发行隔离。
真实资产须独立核对材质、原生画面及连续动作，离线生成成功不代替演出验收。

必须从实际曲库入口进入 Recital Volume，验证所选曲目的按钮可见、候选身份、选曲、播放、暂停、进度拖动、重播及关闭。
日常开发按[证据选择与录像](#证据选择与录像)使用 `roamer`；完整演出最终验收必须记录同版人物、钢琴、乐谱、动作与声音的整曲连续音画及资源采样，
核对音视频轨、采集路由和同步证据，并可正常选曲、控制播放、切换观看位置和退出。
原生全曲不能使用旧轨迹、临时补造动作或虚构数据跨过失败区间；局部研究与技术探针必须保持其实际范围。
若使用开发候选，须固定其 score/plan/performance/audio 及人物、rig、钢琴、几何、动作哈希并明确质量限制。
通过实际截图、AX、状态和资源读回核对 Volume 与 Ornament 可见、退出与重新进入、系统关闭／前后台、窗口重开及旧回调不干扰新资源；
只有需要观察连续转场或时序的部分才另录短片。
记录原生空间稳态帧开销、单个在途时钟请求的延迟、切换峰值内存和资源释放；短 SDK 探针不能替代整曲演出。
Simulator 录像不能证明专业音乐质量、完整人物动作、RealityKit 空间体验或真机时延；不能将基础播放链通过写成 R1 完成。
AVAudioEngine 的运行时告警应保留并追查实际调用与响应，不隐藏 checker，不以简单修改 QoS 或延长超时替代执行边界与生命周期修复。
宿主破音须区分源 PCM 削波与实时 I/O 超载；检查 `coreaudiod` 的 HAL 预算、实际耗时和客户端归属，记录运行时、输出路由及并发负载。独立控制宿主播放、仅 Simulator、App 准备／播放／暂停／关闭与双路同时播放，对照相同设备和音量下的实际输出及超载计数。没有时间对齐的声音证据时，不把日志告警等同于已定位的全部破音，也不把无告警或静音测试当作听评通过。

### 离线指腹测量

先[注册研究动作](../Resources/Music/README.md#研究动作版本)，用 Rain 研究配置在 visionOS 27.2 模拟器构建 Debug，再单独运行 `HappyPianistAVPTests/RecitalTouchExportTests`。
将测试进程环境变量 `HP_TOUCH_MOTION` 设为已安装版本 ID，例如 `satie-gymnopedie-1--hand-thesia`。
默认抽测萨蒂 0.965–3.441、64.66–66.31、96.7–99.69 秒；全轨另设 `HP_TOUCH_FULL=1`。长轨可只为 PianoPerformance 引擎目标启用优化。

测试按原动作帧和琴键事件边界回放 Rain，取十指真实蒙皮与同刻 88 键的有限键面位置。
键面距离不超过 0.4 mm、投影在内、法线相对且通过 0.05 mm 穿透检查，才记为接触。
穿模点是穿透见证在键面上的最近投影，不是有效触键。采样结果不保证帧间连续性，也不评判声音。

确认日志有 `TOUCH_OUTPUT`，在测试 App 的 Documents 取出 `<版本 ID>-touches.json`，按动作文件的名称[保存并重新注册](../Resources/Music/README.md#研究动作版本)。
重新构建两端。运行 `RecitalTouchTrackTests` 核对真实键面、时间窗口、过期文件与舞台交接；无本地触点时不验证真实键面。
在两端播放和暂停，对照[触点颜色和未触提示](configuration.md#r1-欣赏资源)，再切到仅音乐，确认没有残留。

### Rain 原生研究求解

`RecitalNativeMotionGeneration`、`RecitalNativeHandRig`、`RecitalPianoContactSurface` 和 `RecitalSkinSurface+Measurement` 已从 `HappyPianistAVP/Services/Recital/` 迁入现有 `HappyPianistAVPTests/Recital/`。
测试 target、类名、selector 及 Tools 启动入口不变；研究实现通过 `@testable import HappyPianistAVP` 使用真实生产绑定，不扩大运行时 API。
R1 T22 的 `pair-reference-anchor/paused-candidate/`、`red/`、原冻结源码及回执保留原样；其中 `run-current-tests.zsh` 的旧源码副本、设备和缓存路径仅代表原运行。
以后获准恢复时应在新冻结源码上重新核对这些实际参数；不直接重跑旧脚本，也不以应用暂停候选证明迁移等价。

`RecitalNativeMotionGenerationTests.actualRainNativeGeneration()` 是同一原生消费者的显式研究入口。
它从实际曲库唯一匹配 `SeedScores/R1Reference/manifest.json`，准备真实曲谱与演奏事实，
再捕获受信 Rain／钢琴、调用唯一 Core 求解器并复测实际写出的 TRS。
使用 `Tools/Build/stage-rain-research.json`，把下列变量写入隔离源码副本的 Scheme `TestAction.EnvironmentVariables`：

| 测试进程变量 | 值与范围 |
| --- | --- |
| `HAPPYPIANIST_RAIN_MOTION_MODE` | `probe` 只求无演奏时间的准备姿态和真实首音入口；`generate` 按实际首窗时间格求解；`replay` 独立复验已固定检查点的真实前态；`source-export` 只导出该检查点已有的相邻候选。按 Feature Plan 记录并执行本轮预算。 |
| `HAPPYPIANIST_RAIN_MOTION_ITERATIONS` | 每次 solve 的最大迭代数，现有输入范围为 0–200；0 用于绑定与初态诊断。 |
| `HAPPYPIANIST_RAIN_MOTION_OUTPUT` | 本轮独占的绝对输出目录；每次执行在其中创建唯一 UUID 子目录。 |
| `HAPPYPIANIST_RAIN_MOTION_SOURCE_CHECKPOINT` | `replay`／`source-export` 必填：已停止追加的原 `checkpoint.jsonl` 绝对路径。 |
| `HAPPYPIANIST_RAIN_MOTION_SOURCE_SHA256` | `replay`／`source-export` 必填：原检查点完整文件的 SHA-256。 |
| `HAPPYPIANIST_RAIN_MOTION_SAMPLE_RECORDS` | `replay` 必填：逗号分隔的完整 sample 记录 `index`，从零开始；不是时间格序号或物理行号。 |

`replay` 先校验合法检查点前缀、完整输入身份、预算、参数与原材料映射，再取对应原 Attempt 的 `initialValues` 分别求解。
每格完成后保存 `replay-native-record-ID.json`，核对实际左右手参数和改变的原生局部 TRS；`replay-source.json` 保留来源哈希、记录身份和原恢复状态。
它不拼接发布、不自动续算；取消时保留真实完成前缀，不能给 pending 尝试补造结果。测试成功仍须另读实际候选资格、完整表面和原生变化。

`source-export` 复用同一检查点校验和既有研究发布器；迭代参数只用于匹配原预算，不执行新求解，也不创建新检查点或样本。
它不使用 `SAMPLE_RECORDS`，只连接原时间格中相邻的真实候选；保留诊断断格、孤点、取消、pending 和未算范围。
核对导出的 `report.json` 与原报告逐字相同，以及 `source-export-manifest.json` 的来源、范围、拒绝和新增计数。
`motion-N.json` 的来源哈希指向报告字节，不是检查点哈希；首／中／尾加载验证仅核绑定，不能代替几何中点或 GPU 观察。
准备段标题须明确未触键。将实际文件复制到隔离源码的 `Resources/Music/<曲目>/motions/<版本>/motion.json`，
再用 `python3 Tools/PerformanceExport/register_research_motion.py <motion路径>` 刷新现有本地构建列表。
安装前核 bundle 实含候选及逐字身份；`RecitalStageHandoffTests.stageSurvivesSongAndMotionBindingAndWindowHandoff()` 的循环只有实际进入这些候选才有判别力。
随后沿实际 App 入口用 Roamer 核对画面、播放、暂停、seek、切换和关闭，不把空循环通过或导出成功当作原生播放验收。

确认冻结源码与完整输入身份后，在该副本目录运行。下面的 `HP_RAIN_DEVICE` 必须是实际已核对的 visionOS 27.2 设备 UUID；
Scheme 中的输出变量须填写本次实际绝对路径，以回执 marker 核实测试进程收到的配置。
构建依赖同时核对 manifest、resolved pin 与 checkout；研究使用优化的 Swift 和 C，关闭覆盖率。
下面给出首次独立缓存的配方；同版后续轮次复用已核对的 DerivedData、SourcePackages 与 ModuleCache，只为结果包和原件使用新路径。

```sh
HP_RAIN_SOURCE="$PWD"
HP_RAIN_RUN="$(mktemp -d /Volumes/CRH/HappyPianist-RainProbe.XXXXXX)"
xcodebuild test -project "$HP_RAIN_SOURCE/HappyPianist.xcodeproj" \
  -scheme HappyPianistAVP -configuration Debug \
  -destination "platform=visionOS Simulator,id=$HP_RAIN_DEVICE" \
  -derivedDataPath "$HP_RAIN_RUN/DerivedData" \
  -clonedSourcePackagesDirPath "$HP_RAIN_RUN/SourcePackages" \
  -onlyUsePackageVersionsFromResolvedFile -skipPackageUpdates \
  -resultBundlePath "$HP_RAIN_RUN/probe.xcresult" \
  -parallel-testing-enabled NO -enableCodeCoverage NO \
  -test-timeouts-enabled YES \
  -default-test-execution-time-allowance 1920 \
  -maximum-test-execution-time-allowance 1920 \
  CODE_SIGNING_ALLOWED=NO ENABLE_TESTABILITY=YES \
  SWIFT_OPTIMIZATION_LEVEL=-O SWIFT_COMPILATION_MODE=wholemodule \
  GCC_OPTIMIZATION_LEVEL=3 \
  CLANG_MODULE_CACHE_PATH="$HP_RAIN_RUN/ModuleCache.noindex" \
  R1_STAGE_CONFIGURATION="$HP_RAIN_SOURCE/Tools/Build/stage-rain-research.json" \
  R1_STAGE_ASSET_ROOT="$HP_RAIN_SOURCE" \
  '-only-testing:HappyPianistAVPTests/RecitalNativeMotionGenerationTests/actualRainNativeGeneration()'
```

测试的实际任务 owner 在 1800 秒截止时取消求解并保留失败／恢复记录；XCTest 的 1920 秒上限为收尾留余量，外层命令上限为 3600 秒。
每轮保存实际退出码、终态时间、原始日志、xcresult、源码与依赖身份；中断后先核已有运行和终态，再接续。
`RAIN_NATIVE_GENERATION_REPORT` 证明报告已落盘；`probe` 另外以 `RAIN_NATIVE_BINDING_ROUND_TRIP` 和 `RAIN_NATIVE_RESEARCH_LOADER_DIAGNOSTIC` 核实绑定往返与加载链确实执行。
`replay` 用每格的 `RAIN_NATIVE_REPLAY_STARTED`／`RAIN_NATIVE_REPLAY_COMPLETE` 对照所选原记录和实际结果；它不运行 `probe` 的两项静止诊断，也不导出研究 clip。
`source-export` 用 `RAIN_NATIVE_SOURCE_EXPORT_STARTED`／`RAIN_NATIVE_SOURCE_EXPORT_COMPLETE` 与 `RAIN_NATIVE_RESEARCH_CLIPS` 核对实际来源和导出数量；这些 marker 不证明 GPU 播放。
Suite 通过、报告完成或探针被跳过均不能代替相应的质量与真实副作用验收。

求解模式输出报告、原始顺序追加的 `checkpoint.jsonl` 和恢复摘要；`probe` 另有绑定往返诊断。失败保留已完成样本与未计算范围；`source-export` 只读取原检查点。
当前恢复摘要可回读真实前缀与最后候选参数，不会自动续算；超时后先核对这些原件，不把整窗重跑当作断点恢复。
`solverDiagnostics` 按真实迭代索引保留最后接受步及其后的试探；未记录后续试探时明确说明，不能把最后接受步改称停止步。有限范围的诊断 DTO 显式标记非有限数值，姿态与动作 JSON 的严格数值编码保持不变。定位停止原因时使用同输入确定性复现，逐字段比较原有结果，并保留真实原面法线和约束余量。
`blockAcceptance` 只记录 Core 实际到达的原保留门比较，包含块身份、物理改善、Armijo 判据及触发拒绝的原安全行；它不改变短路表达式或追加几何求值。
缺失的旧记录保留为 `nil`；当前记录为 `[]` 表示该 trial 没有块到达这次比较。旧安全行不存在时，也与测得零残差区分。
按原尺度还原的米制行残差是搜索约束量，不能称为完整原生表面的穿透测量。
检查点的 `acceptedUpdate` 只是数值候选资格，Debug 研究发布可以携带明确的接触残差，不能称为完整演奏通过。
研究导出只连接原计划时间格中严格相邻的真实候选；不具候选资格（如 `noAcceptedUpdate`）的采样、入口拒绝、缺格或非法绑定断开区间。
无演奏时间的准备步及静止合同加载诊断不写成演出帧，正式完整动作入口继续拒绝研究候选。
2026-12-12 已实际执行 0、16 和 200 次上限的端点探针，回执见[本地数值研究](../.github/features/r1-recital-performer/research/2026-12-12/native-rain-generation/)；
200 上限时首音在 59 次接受更新后停为 `noEffectiveStep`，仍距键帽约 6.40 mm。
同输入安全行取证通过 5 个 Core 测试定义／12 个实例及 3 个原生测试，全部原报告字段除耗时外逐值相同，绑定与恢复文件逐字相同；原件见[本地安全行回执](../.github/features/r1-recital-performer/research/2026-12-12/native-rain-generation/round2/safety-row-diagnostics/)。
最后一个试探的左手改善与 Armijo 判据成立，但原键体支撑行从约 −1.064 nm 残差变为 +1.993 nm，仍被原安全门拒绝；右手块的局部判定可保留，但该共享 trial 整体未接受，没有新增发布姿态。此观察没有修复算法或证明实测穿透。
`probe` 从准备姿态直接跳到首音入口；`generate` 从零时刻按真实时间格连续 warm-start，因此不能用端点探针的残差推断整窗路径也失败。
首次全窗尝试在原 1800 秒 owner 预算结束后取消，完整前缀包含准备样本及 46 个计时样本，最后完成到 0.7487 秒；另有 1 个未完成尝试和 210 个未计算时间格，尚未到首音、共享采样中点或发布。
原件与逐字校验见[本地全窗前缀回执](../.github/features/r1-recital-performer/research/2026-12-12/native-rain-generation/full-opening-200-v1/receipt.json)。返回样本的完整表面通过，不代表其内部被拒试探也通过。
该前缀的 3 个断格暴露了已知局部原面问题被错误扩为全顶点否决的归属缺陷。修复仅限定可核对的原面归属；缺失或矛盾身份仍全局否决，最终完整 Native 审核不放宽。
相同测试在旧实现得到真实断言失败，仅替换归属函数后 7 个定义／9 个实例通过，覆盖独立块、结构耦合、坏原生几何和最终共享试探；见[本地归属回归](../.github/features/r1-recital-performer/research/2026-12-12/native-rain-generation/surface-issue-attribution/)。
随后从原检查点 74／78／80 的真实 Attempt 前态独立重放，分别得到 64／41／38 次接受更新；3 格右手均有 6 个实际 Float 原生局部矩阵改变，第 74 格左手另有 18 个改变，其余两格左手保持原态。
写出前后测量逐值相同，完整手部表面与 88 个闭合键体审核均 clear；Core／原生最大差约 0.230–0.231 µm。仍有约 1.434／2.503／2.934 mm 的准备目标残差，0 个音乐接触，末尾不合格试探继续拒绝。
原件见[本地三格原生回执](../.github/features/r1-recital-performer/research/2026-12-12/native-rain-generation/surface-issue-attribution/native-replay-v2/receipt.json)。这证明归属修复恢复真实独立更新；3 个离散结果不回填旧轨迹，也不代替新版本完整连续路径与播放验收。
三个旧断格的左前臂局部扭转参数均在工程搜索盒下界 −0.5 rad；该范围未经自然域或视频标定，不能据此称人物自然不可达，本轮归属修复保持它不变。
原全窗前缀另经 `source-export` 实测导出两段准备诊断：35 帧覆盖 0–0.565689655 秒，7 帧覆盖 0.648879310–0.748706897 秒；2 个原生测试通过，0 失败／跳过。
42 帧的 16,506 个关节 TRS 均逐值来自原样本；3 个诊断断格和 1 个孤点被拒，原取消与未算范围保留，无新求解、检查点或几何中点审核。
来源与产物逐字证据见[本地准备段导出回执](../.github/features/r1-recital-performer/research/2026-12-12/native-rain-generation/preparation-source-export/receipt.json)。

这两段原样候选随后在同一冻结源码的 Debug 研究配置安装；实际 bundle 的候选哈希与曲谱身份吻合，既有 StageHandoff 测试真实遍历两候选并通过，核对同一实体、曲目切换和原生 rest 恢复。
visionOS 27.2 上的 Roamer 全景、近手及原速短录显示人物和钢琴真实呈现；第 1 段末期左掌逐步侧倾，右手变化较小，可见部位未发现绑定爆裂或脱离。
第 1 段自然结束后用现有 Space 播放／暂停入口重播，在实际位置 0.4265667 秒暂停并由后次观察确认稳定；真实滑块拖动到 0.3816458 秒且保持暂停。
切到第 2 段后位置重置到 0.6488959 秒且不自动播放，随后播放自然结束于 0.7486875 秒；切到“仅音乐与琴键”恢复可见静态手臂，关闭回到曲库，Roamer handoff 恢复原生相机。
两段不足一秒，整数时间文字均可能显示 0:00；用实际 slider／transport 值核验。音频范围向内取整，第 1 段实际结束为 0.5656875 秒，不能宣称精确 authored 末帧已呈现。
原速录像保留 2／1 个掉帧及约 39.44／54.02 ms 最大间隔；记录末段与自然结束截图的可见手型相符，不代替逐帧连续几何、触键或音画同步验收。
手型仍偏伸展，左腕部分遮挡，与参考视频的腕指协调尚有差距；专业自然度未通过。
鞋在可见房间地面上方，但作者坐标 Y=0、Volume baseplate 与房间地面未证重合；静态支承／场景放置尚未验，清除研究动作未见足部相对琴的新偏移。
关闭后的曲库 AX 恢复，原生相机复位后预览仍局部出画；完整空间布局恢复未核销。第 2 段约 0.1 秒，未另抢测主动暂停。
原件、实际位置、候选与设备身份见[本地准备段原生回放回执](../.github/features/r1-recital-performer/research/2026-12-12/native-rain-generation/preparation-native-app/receipt.json)。该范围属于冻结源码，不包含并行记谱改动。
归属修复后的新全窗沿同一入口、同 200 次上限与 1800 秒 owner 预算从零生成，未拼接旧前缀或三格重放结果；1157 个冻结输入在运行中逐字不变。
原 74／78／80 三个断格在这次从零计算中分别得到 57／64／68 次接受更新，与独立重放结果分开记录。
本轮在 owner 截止后取消，实际测试约 1808 秒、xcodebuild 退出 65；完成无演奏时间的准备样本及 45 个连续计时样本，后者包含 25 个收敛与 20 个接受更新候选，已完成的时间格前缀没有缺口。
末完整时间为 0.732068966 秒；0.748706897 秒的尝试未完成，另有 211 格未开始，共 212 格没有完整结果。所有已返回样本的写出前后测量逐值相同、完整表面 clear，仍有 0 个音乐接触、0 个几何中点审核、0 个发布片段。
最慢的已完成记录 92 耗时 399.387 秒，其中 Core 为 397.459 秒；其 200 次接受更新仍留下约 5.150 mm 的准备目标残差，不能把迭代上限或计算量解释为物理不可达。
原始退出、完整检查点、取消／恢复范围、逐格耗时和输入身份见[本地修复后全窗回执](../.github/features/r1-recital-performer/research/2026-12-12/native-rain-generation/full-opening-200-c07-v1/receipt.json)。
随后从记录 92 的原 Attempt 91 重放，并在实际 solve 内只对该测试 App 采集一次 60 秒 Time Profiler。1 个原生测试通过；仅排除耗时后，样本 4,787 个叶值与原记录完全相同，1157 个输入未变。
58,121 条采样均来自所核 PID；Core 调用祖先内的权重共 54.341 秒，手部原面审核占 30.513 秒、键体审核占 15.223 秒，Native 回调内的运动学仅 0.379 秒。
这些是一次采样区间的统计权重，不是实际 CPU 或 wall 时长；保留未知输入表警告、优化栈的未解析／去重占位和采样开销。回放 wall 为 409.855 秒，不能把与原始未采样时长的差值全部归因于 Profiler。
本轮据此优先处理精确几何热点，已静审但未编译、未测试的 worlds-only 候选保全后撤回；这属于优先级取舍，不称候选性能测试失败。原 trace、符号化依据、互斥分类规则、逐值对照及候选差异见[本地性能诊断回执](../.github/features/r1-recital-performer/research/2026-12-12/native-rain-generation/performance-record92-baseline-v1/receipt.json)。
精确几何热点随后仅将 3／6 元素的临时数组改为固定容量临时存储，保持原 Int128／分数判定、次序和原面身份。原实现与替换实现使用同一新增测试，分别通过 8 个定义／26 个参数实例，0 失败／跳过；覆盖特征排列及尺度、可表示的正间隙、真实共享点／材质缝、容量及身份、非法姿态和原生指节折叠反例，原件见[原实现基线](../.github/features/r1-recital-performer/research/2026-12-12/native-rain-generation/skin-surface-storage/baseline/receipt.json)与[替换实现回执](../.github/features/r1-recital-performer/research/2026-12-12/native-rain-generation/skin-surface-storage/candidate/receipt.json)。
同一原 Attempt 91 随后在无 Profiler、同优化／锁版／设备／200 上限下实际重放。1 个原生测试通过，1157 个启动／结束输入哈希一致；原记录 92 与前次重放各 4,787 个非计时标量、类型及 Double 位模式（含正负零）、空容器和结构均无差，整份回放报告去除样本两项计时后也无差，检查点样本含计时逐值等于报告，Native 观察、来源与恢复记录一致。
本次样本 wall 为 349.133 秒、Core 为 346.733 秒，原未采样记录分别为 399.387／397.459 秒；观察到 wall 少 50.254 秒（12.583%）、Core 少 50.726 秒（12.763%）。同时存在另一设备的记谱测试及独立 Python 导出负载，已保存运行中和结束后 CPU 快照；这些是单次实测，不是独占条件、稳定倍率或严格因果收益承诺，构建时间不计入样本计时。
该存储替换已采用；运动求解、200 次接受更新及约 5.150 mm 残差不变，完整表面仍 clear、写出前后测量一致、音乐接触仍为 0。它不构成首音、连续全窗、GPU 画面或演出质量通过；原件、全部逐值比较及范围见[本地存储替换实际回放回执](../.github/features/r1-recital-performer/research/2026-12-12/native-rain-generation/skin-surface-storage/record92-replay/receipt.json)。
记录 80 的最后第 16 个试探槽实际报出 4 对左手无名指／小指材料面自交；全局面 313／373／2025／2038 对应原面 1590／1650／7581／7594，映射按[原生源捕获](../.github/features/r1-recital-performer/research/2026-12-12/rain-research-binding/receipt.json)核对。
这些失败试探继续被拒绝，返回的最后接受姿态仍完整 clear；原运行没有保存该试探的约束行清单。
后续仅从同一固定检查点重建记录 80，通过 393 个关节姿态、参考完整表面 clear 及整份失败 Native Trace 的逐值守卫后，复算现有约束准备。1 个原生测试通过，0 个新 solve、QP、检查点、样本或发布。
4 对原面在 Native 顶点上可证明分离，在对应 Core 顶点上无法证明分离，因而当前准备过程没有建立这些行；空值与零残差区分。两表示的最大对应顶点差约 0.1885 µm，Native 最近特征距离约 4.177 nm。
对保存 Double 值的独立精确有理投影及三角面平面截线复核支持 Core 四对交叉、Native 四对不交叉；这是本次固定输入重建的离线数学核查，不是原运行行记录或 GPU 证据，投影区间量也不是穿透深度。适配补丁、身份与原件见[本地行复算回执](../.github/features/r1-recital-performer/research/2026-12-12/native-rain-generation/row-audit-record80-v1/receipt.json)。
随后构造以 Native 参考间隙锚定 Core 相对位移的修复候选，保持完整原面后验门不变。旧实现专项实际执行 12 个实例，7 个通过、5 个按预期因缺行失败，未跳过；见[旧版反例回执](../.github/features/r1-recital-performer/research/2026-12-12/native-rain-generation/pair-reference-anchor/red/receipt.json)。
原专用设备在反例完成后被移除，替代设备已用相同 visionOS 27.2 runtime 建立并启动成功；用户要求暂停后关闭该设备，新版专项尚未启动。
两份未经验证的候选源码已按哈希归档，主工作树恢复已提交实现；恢复材料和实际停止状态见[暂停回执](../.github/features/r1-recital-performer/research/2026-12-12/native-rain-generation/pair-reference-anchor/pause-receipt.json)。
恢复时先通过新版专项，再以原 Attempt 79 重放 Record 80；不能将旧版反例或静态审查视作根修有效的证据。
完整 0–4.17 秒首段、首音、松键、连续路径和正式演出交互仍待真实验收。

### 手部建模素材

- `bothPackagedHandRigsMatchTheAuthoredSkeletonContract` 直接导入左右手 USD，核对 21 个关节的顺序、绑定姿态和朝向。这只证明建模素材契约，不证明演奏中指腹正确触键。

## 证据分层

| 层级 | 能证明 | 不能替代 |
| --- | --- | --- |
| 单元/组件测试 | 规则、模型、输入输出、事务、渲染约束 | 完整平台生命周期与真实设备 |
| Simulator 集成 | target、场景生命周期、权限模拟、资源契约、用户路径 | 真机追踪、延迟、音画同步、舒适度 |
| 离线模型与资产检查 | 模型几何、资源身份与显示诊断 | 原生 RealityKit、真实曲谱、手部与音频 |
| Vision Pro 真机 | 真实输入输出、空间尺度、遮挡、稳定性、帧时间、延迟与恢复 | 专家审美 |
| 钢琴家盲评 | 表演质量 | 软件正确性 |

真机按设备、OS、音频路由、曲谱与物理标定版本记录帧时间、音画时差、音频中断／路由变化恢复、真实空间操作及资源释放。
无可靠同步或实际 onset 的样本须标明证据不足。
只保留授权的聚合证据，不导出原始 MIDI、音频、手部帧、序列号或绝对路径。

专家评价在收样前冻结 rubric、随机化 sample。
具体专业能力 Gate 见[质量边界](piano-performance-quality.md)。

## 已有证据及缺口

- 2026-12-12 · 退役旧练习与 AI 产品：visionOS 27.2 Debug arm64 的 App/Host/UI 测试目标 build-for-testing 与 macOS arm64 Debug 构建通过；实际 SPM 依赖检查通过。共享核心已完成的 Swift Testing 运行报告 388 项，其中人物接触求解 `storedCorrectedPathsRespectNewSurfaceDependencies(.unknown)` 一项出现两条失败断言；清理前 `5f652026` 的独立源码副本复现相同失败，未更改求解器或其断言。其余耗时回归未完成；当前无可用 27.2 模拟器设备，未执行原生 UI 和真机验收。本记录不是完整 R1 交付证据。
- 2026-12-12 · 退役收尾：移除旧交互 transport、游标、练习区间存档和曲库休眠服务包装；保留演奏事件、节拍、区间、手别和引导调度。visionOS 27.2 Debug arm64 build-for-testing、macOS arm64 Debug 构建、离线演奏导出工具构建通过；共享核心定向测试 111 项及依赖检查器 28 项均通过，实际 SPM 检查覆盖 10 个 package／32 个 target。专用 visionOS 27.2 模拟器首次运行 4 个 UI 测试，曲库无练习入口、连续打开／关闭／重开通过，另两项因旧版固定时长断言失败；核对当前曲目归档时长及原生音频尾音规则后修正断言，播放／暂停／恢复、播放中谱面跟随／关闭重测 2 项均通过。定向 Host Tests 6 项通过，覆盖真实曲谱音符与引导同步、事件时间调度、播放契约及聚合诊断、曲库选择持久化。未更改曲目、音频或动作数据。完整共享核心／记谱回归和真机验收仍未完成，既有接触求解失败不计作退役修复。
- 2026-12-12 · 应用诊断模块退役：删除 Diagnostics／DiagnosticsTests target、双端 App 日志采集与导出入口、离线导出工具及曲库事务的诊断依赖；独立错误处理、事务恢复和研究度量保留。macOS 27.3 宿主 Swift Testing 定向测试 95 项通过（含本地采样器 7 组控制器参数化测试）；visionOS 27.2 arm64 Simulator Host Tests 4 项、UI Tests 2 项均通过，无失败或跳过。验证曲库正常呈现且无诊断／练习入口、恢复阻塞事实与事务隐私、实际播放序列及区间归约。Xcode 27.2 双端 Debug 构建、离线演奏导出工具构建及 29 项依赖检查器测试通过；真实 SPM 图覆盖 10 个 package／30 个 target。保留历史日志与研究证据，不新增兼容层。本轮未执行完整记谱／动作回归与真机测试，既有接触求解失败仍未修复。
- 2026-12-12 · FullModel 测试前提校正：用原 binary 重现旧 `.unknown` 的两条 Red，并核对实际原面身份与最后一次接受试探；将该场景明确为有身份退化面，另增无原面身份的全局拒绝反例。Xcode 27.2／Swift 6.4.2 的 macOS 27.3 定向测试 2 个定义／5 个实例通过，同一增量构建的完整 PracticeTests 389 个定义通过，均无失败或跳过。三类既有场景的 trace 仅正规化模式名与新增身份诊断字段后，结构、类型及 Double 位模式均无差；生产求解器和阈值未修改。这修正前述旧测试预期，不代表 R1 动作质量缺陷已修复，也未核销完整记谱或原生演出。原 Red、复验及对照见[夹具校正证据](../.github/features/architecture-refactoring/research/p1-fullmodel-fixture/README.md)。
- 旧产品历史验证保留在[归档分支](https://github.com/chiimagnus/HappyPianist/tree/archive/practice-and-ai-2026-12-12)，不计作当前 R1 的验收。
- 2026-12-05：源提交 `b39c0ea7`，Xcode 27.2，visionOS 27.0 Simulator 独立 package scheme 测试通过；
  xcresult 总计 238 项通过、0 失败、0 跳过（含参数化测试的 244 次运行）。同日浏览器原型 17 项测试、类型检查及构建通过；
  构建提示部分 JavaScript chunk 体积较大；这些结果不等于完成浏览器视觉或性能验收。
- 专业语料的 `ProfessionalCorpus/manifest.json` 包含四项缺少合法样本的 blocked 记录；
  真机与钢琴家盲评的证据状态见[质量边界](piano-performance-quality.md)。
  私有资源缺失或跳过的测试不能计为资源集成通过。

每次验证记录 commit、SDK/OS/设备、命令及退出状态、适用条件与覆盖、
fixture/score/calibration revision、失败复现、逐项未测原因与影响、补验方式、证据位置。

### 2026-12-15：按需输出测试证据

日常数值边界、条件演奏符号、无音高符号与坐标回归仍完整执行渲染、来源验证、像素计数及 SHA-256；仅在指定原有证据环境变量时编码和写入 PNG / JSON。冻结同源选择性验证（6 个定义）14.476 s → 2.165 s（6.69×）；显式证据模式 14.136 s → 13.832 s，均通过，236 份产物路径一致，196 份逐字节一致；其余为四个 Swift 字典反射字段的顺序或输入文件绝对路径差异，PNG / MusicXML 全部逐字节一致。完整测试扫描因专业参考曲目中重复全谱节奏位置查找主动中断，保留真实日志及失败，不作为全量通过依据。

### 2026-12-15：来源地址查找索引

专业曲目全谱滚动采样发现每次局部节奏位置查询重复扫描全谱列。布局构建时按精确访次与小节局部地址索引节奏、属性与插值锚点；保持书写顺序、部件身份与原有边界选择。1,200 访次、2,400 部件小节同源压力测试 17.866 s → 0.090 s（198.5×），六个横向间距定义全部通过。完整 PianoNotation Debug 182 定义的 4 条原有失败已在 6385947e 原版逐条复现。HappyPianistCore 的 10 个来源、零时长、基准图及专业曲目回归（未打开额外三宽度三遍滚动扫描）通过并生成 44 份真实参考产物。

### 2026-12-15：固定谱首逐行精确字节比较

相等行段使用原生 memcmp 精确判等，仅对真实差异行段计数 RGBA 像素；无采样、容差或断言缩减。标量预言机覆盖完整、空、部分及末列区间与各颜色通道。固定谱首 15 个参数实例选择性执行 2.079 s；完整 PianoNotation Debug（增加一个预言机定义）75.905 s → 3.831 s（19.81×），183 定义结束、4 条原有失败保持。

### 2026-12-15：全包验证记录

HappyPianistCore Debug 在保留参考曲目与语义探针、未启用额外全谱滚动压力扫描的条件下，694 个测试定义实际结束，墙钟 340.642 s；三个目标通过，NotationIntegrationTests 的 58 条失败在中断原基线（48 条）及恢复原间距源码的定向复测（10 条）逐条复现。完整 PianoNotation Debug 的 183 个定义实际结束，4 条原有失败已复现。尚未取得同范围完整优化前后基线或 Release / 全谱压力 Gate，不能认定全局 100×。证据：.github/features/piano-notation-engine/research/test-speed-20261215/。
