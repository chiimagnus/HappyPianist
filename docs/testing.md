# 验证与测试

测试证明实际行为，不以构建成功、日志片段或测试数量代替交付验收。
当前产品验收只使用 macOS；正式安装与隔离测试各用自己的标识和数据。
Vision Pro 真机、Simulator 及空间测试入口仅保留给未来明确恢复该平台验收时使用。本机验收不宣称已验证空间专属能力。

## 运行入口

| 目的 | 命令或入口 |
| --- | --- |
| 独立音乐包 | `swift test --package-path Packages/<包名>`，各包 README 说明公开能力 |
| 共享核心 | `swift test --package-path Packages/HappyPianistCore` |
| Mac App Host（曲库、舞台和内部人物验收） | `xcodebuild -project HappyPianist.xcodeproj -scheme HappyPianistMac -destination 'platform=macOS' HAPPYPIANIST_MAC_BUNDLE_IDENTIFIER=com.chiimagnus.HappyPianistMac.HostAcceptance -only-testing:HappyPianistMacTests test` |
| Simulator / Host | `make test:simulator SIMULATOR_ID=<udid>` |
| 原生 UI | [独立原生 UI 测试](#独立原生-ui-测试) |
| 空间交互 | [Roamer 取景与录制](#roamer-取景与录制) |
| Vision Pro 真机 | `make test:device DEVICE_ID=<udid>` |
| 资产 | [钢琴](piano-assets.md) · [人物](../Tools/Performer/README.md) |

优先用 Mac 宿主证明最终结果：用隔离的曲谱文件夹核对曲目发现、版本配对、源文件变更、断开及原件不被修改；
可独立挂载的原生界面也在宿主检查。系统授权和冷启动恢复须走签名 App 的真实目录选择器，不能用直接注入目录代替。
只有系统选择器、前台菜单或跨窗交接等宿主无法证明的整 App 行为才补 XCUITest，不重复运行同一套逻辑。
图形测试使用独立应用标识和临时数据，独占图形会话；不接管正式 App 或使用 Peekaboo 验收。

SwiftPM 与宿主使用 Swift Testing；独立 UI 目标使用 XCTest/XCUIAutomation。
共享核心不自动执行其依赖包的独立测试。

Xcode 测试选择器使用实际 target 与完整函数签名；无参函数也保留括号。
核对真实测试定义、参数实例、跳过、失败、退出状态及 xcresult；零执行不算通过。
复用已构建二进制前核对源码、配置、实际产物身份。各并行任务独占可写构建、结果与夹具目录。
Makefile、scheme 和测试脚本是命令及超时配置的真源；不以延长超时掩盖卡死。
外层命令预算覆盖测试及收尾，轮询不缩短任务寿命。

<a id="mac-motion-host"></a>
## Mac 模型与动作宿主

使用[上方 Mac App Host 命令](#运行入口)。将私有夹具放进隔离宿主可读的位置，不提交原谱或模型。
以下是**测试进程**变量名；从 shell 注入 `xcodebuild test` 时加一层 `TEST_RUNNER_`。
例如模型切换的原谱用 `TEST_RUNNER_HAPPYPIANIST_SWITCH_MODEL_SCORE`；
K.2 持键用例的进程变量本身带前缀，从 shell 注入时用 `TEST_RUNNER_TEST_RUNNER_HAPPYPIANIST_BEARING_K2_SCORE`，演奏文件同理。

| 验证内容 | 测试与夹具 |
| --- | --- |
| 独立舞台导入 | `RecitalPerformerHostTests` 默认验证包内主模型。自备舞台用 `HAPPYPIANIST_PERFORMER_STAGE_CONFIGURATION` 指向已装配的 `R1Stage.bundle/configuration.json`。 |
| 播放中切换模型 | `changingTheModelPreservesThePlayingVersionAndKeepsMotionOnItsOwnRig()`。按[Mac 模型配置](configuration.md#mac-models)装配林秋和双手；用 `HAPPYPIANIST_SWITCH_MODEL_SCORE`、`HAPPYPIANIST_SWITCH_MODEL_ACTION`、`HAPPYPIANIST_SWITCH_MODEL_ALTERNATE_ACTION` 传同谱原件、全身版和双手版。验证时钟保留、动作不串用，以及关舞台后改模型再打开。 |
| 独立足部 | `sustainFootPlaysWithoutHandCalibration()`。用 `HAPPYPIANIST_FOOT_ONLY_CONFIGURATION` 传只有足部标定的装配舞台，验证脚部和踏板回程及不进入手部捕获。 |
| 局部动作回放 | `embeddedClipRestoresThePerformerOutsideItsWindowAndKeepsTheFullScore()`。用 `HAPPYPIANIST_PERFORMANCE_SCORE`、`HAPPYPIANIST_PERFORMANCE_FILE` 传原谱和实际范围短于曲目的同版动作，检查进出区间时的姿态及音乐、琴键。 |
| 同谱切换版本 | `switchingNativeMotionVersionsKeepsTheScoreAndStage()`。用 `HAPPYPIANIST_VARIANT_SCORE`、`HAPPYPIANIST_VARIANT_A`、`HAPPYPIANIST_VARIANT_B`、`HAPPYPIANIST_VARIANT_TIME` 传原谱、两份同模型动作及一处姿态有差异的秒数。 |
| K.2 持键 | `aRemoteAttackCannotPullTheOldFingerOffBeforeRelease()`。进程读取 `TEST_RUNNER_HAPPYPIANIST_BEARING_K2_SCORE` 和 `TEST_RUNNER_HAPPYPIANIST_BEARING_K2_PERFORMANCE`，使用冻结原谱和计划。 |
| 琴键前木条 | `frontRailEvidenceMatchesNativeDecodedPerformance()`。用 `HAPPYPIANIST_FRONT_RAIL_ARCHIVE` 指向 K.2 Trinity 的 `fingers-contact.hpperformance`，对照完整与按包围盒筛选的原面见证。 |

装配变更后，用同一构建目录从非空备选清单切回空清单，检查没有遗留模型。
音频时序、琴键机构和谱纸分别由 `RecitalAudioLifecycleTests`、`RecitalKeyboardClockTests` 和 `RecitalScorePaperTests` 覆盖。

### 生成并冷读首个完整触键

运行 `RecitalPerformerMotionHostTests/publishesAndPlaysTheOpeningStrokeOnTheNativeStage()`。
传入 `HAPPYPIANIST_PERFORMER_STAGE_CONFIGURATION`、空输出目录 `HAPPYPIANIST_PERFORMER_MOTION_OUTPUT`，
再用 `HAPPYPIANIST_PERFORMER_MOTION_SCORE`、`HAPPYPIANIST_PERFORMER_MOTION_PLAN` 指定同目录的原谱与无动作演奏文件。
可用 `HAPPYPIANIST_PERFORMER_MOTION_FROM`／`HAPPYPIANIST_PERFORMER_MOTION_THROUGH` 指定起止物理音 ID。
测试保留报告和发布拒绝原因；仅当整段连通才导出、冷读并验证首音的按、持、松。不以此代替[完整演出验收](#r1-quality)。

## 选择性测试与集中回归

| 时机 | 验证范围 |
| --- | --- |
| 日常修改 | 可复现缺陷先 Red→Green；按影响运行包与宿主测试，必要时补完整 App 交互验证 |
| 工作包合流 | 按实际依赖扩大回归；共享契约变化、无法确定影响或出现关联失败时提前执行相关完整套件 |
| 阶段验收 | 对最终组合源码统一执行阶段要求的完整 Debug／Release、适用 opt-in 和真实产品验收 |

```sh
swift test --package-path Packages/HappyPianistCore --filter '<suite 或测试名正则>'
```

不因每个候选或提交重复阶段级全量回归，也不减少参数、异常、边界、极端条件及可行组合。
复用旧证据须证明源码影响范围、输入、环境与原断言仍适用。
定向通过不代表全量通过；既有失败和未执行条件保持可追踪。

### 最大可行覆盖

按真实失效模式确定维度：数据与规模、配置与权限、状态转换、并发与取消、资源生命周期、平台与设备。
有限组合尽量完整覆盖；规模过大时覆盖每个取值、边界、已知失败及尽可能多的交互组合。
未测项逐一记录原因、影响、替代证据、补验条件及是否阻塞交付。
使用授权夹具和隔离环境，不操作真实用户数据。

<a id="independent-capability-acceptance"></a>
## 独立能力验收

架构迁移须同时验证[职责与能力保全](architecture.md#independent-capability-contract)、编译／链接依赖闭包及生产消费者。

- 独立目录以普通 import 调用公开 API；不携带 App、无关包、旧缓存或额外解析器补齐能力。静态谱面不链接演奏求解器。
- 格式语义、通用音乐规则、产品映射、原生资源分别由实际所有者验收。保留原输入、来源身份、错误优先级、完整结果和断言。
- 行为变化须有明确决策及精确对照；性能比较使用同输入、环境、完整工作量及实际结果，
  不把部分解析或独立内核计时当作端到端耗时。

<a id="notation-engine-acceptance"></a>
## 专业钢琴记谱引擎验收

独立 MusicXML、MusicCore、ScorePerformance、PianoNotation 与共享产品准备／集成测试在 macOS 验收。
PianoNotation 只消费中立书写事实；真实跨包测试验证从源谱、准备与演奏关联到 Canvas／纸面输出。
不为独立记谱阶段启动 Simulator 或新增专用 App。只有共享测试无法验证、且现有 Mac App 已提供对应入口时，
才补充实际 Mac 操作。
原平台 golden、空间显示与设备条件仅在恢复 Vision Pro 验收时通过该平台核对。

### 并行与证据输出

彼此独立的 MainActor 视觉测试可复用一次构建，按精确且互斥的函数名分为 2–4 个进程：

```sh
python3 Tools/Testing/test-notation-shards.py \
  --scratch-path "$build" --cache-path "$cache" --output "$new_run" \
  --group partGroupGraphsReachMappedColumnsAndBothNativeSurfaces \
  --group pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath
```

全包可使用 `--all --workers 4` 替代 `--group`，自动发现并分组；命名套件保持完整，
非记谱目标单独执行。阶段验收须开启所有适用专项，跳过不算通过。
默认使用 Debug；Release 加 `--configuration release`。
两种配置都由 `swift test list` 一次构建并发现支持 `@testable` 的测试，
分片复用同一组二进制，不再构建。
以上路径由调用者指定，输出目录必须不存在；具体参数见脚本 `--help`。
构建及发现诊断与测试清单分别写入 `build.log` 和 `discovered.log`；回执保留命令退出及两份日志的哈希。
脚本隔离 `NOTATION_TEST_TEMP_DIRECTORY`、`TMPDIR` 及每组证据路径，核对二进制身份与退出状态，
并通过 Swift Testing 结构化事件逐一核对测试定义及参数实例起止；
通过 `--evidence` 启用额外证据，不继承共享可写输出。
独立进程不能代替同进程顺序、首次冷绘制或完整阶段验收。

日常回归不生成无消费者的 PNG／JSON；正式取证启用相应证据环境变量。
真实源读取、原生渲染、必要哈希和完整像素断言始终执行。
共享像素扫描用精确实现及标量对照验证，不减采样、不放宽阈值。

### 专业记谱对照

按本次变更核对适用记谱规范、真实输入、源谱属性、排版几何、实际墨迹及演奏不变性。
成熟制谱引擎仅作独立对照；专业可读性仍需人工审图，几何测试不证明出版级排版。

| 环境变量 | 专项 |
| --- | --- |
| `NOTATION_SEMANTIC_RED=1` | 原谱语义与严格回归；名称不表示允许失败 |
| `NOTATION_REFERENCE_PROBE=1` | 冻结曲目、实际准备链和原生渲染 |
| `NOTATION_REFERENCE_SWEEP=1`（同时启用 probe） | 全部小节起点、三种视口的重复滚动布局与符头重叠观察 |
| `NOTATION_FROZEN_SCORE_DIRECTORY` | 参考 probe 的私有原谱目录，按既有 SHA-256 匹配 |
| `HAPPYPIANIST_RACH_STAFF_SOURCE`、`HAPPYPIANIST_UNDER_PRESSURE_SOURCE` | 对应真实曲目专项的冻结输入 |

阶段 Gate 开启全部适用条件，固定合法输入及环境，对受影响的独立包与共享核心执行 Debug 和 Release 完整测试。
缺失的私有曲目不补造、不提交；不能将未启用专项计作通过。
参考曲目公开夹具见 [ReferenceScores](../Packages/HappyPianistCore/Sources/HappyPianistTestFixtures/Resources/Fixtures/NotationFidelity/ReferenceScores/README.md)。
独立记谱对照仍使用记谱夹具；已退役的内置曲库性能快照不再运行。

### 纸面栅格的迁移对照

macOS 严格基准由 `GrandStaffNotationVisualGoldenIntegrationTests` 和包内 `visual-macos.golden.txt` 持有；
原 visionOS golden 独立保留。滚动谱与纸面使用实际原生 Canvas；纸面直接绘入固定 2× 不透明 sRGB RGBX 位图。

固定 OS、SDK、依赖、字体、源谱及调用顺序，分别验证 Debug／Release。
首次纸面渲染另用新进程定向执行 `writtenPaperKeepsStrictMacOSPixels`。
迁移比较保留首轮及后续原始 buffer、完整哈希、几何和失败；受控串行使用 `--no-parallel`。
已有 words／partwise 反例按 plain、inherited、explicit 的 viewport→paper 顺序重放三轮。
不通过预热丢弃、重试取绿值、遮罩、容差或自动重录 golden 消除差异。
环境改变时同环境重跑两版；确需改变预期，须独立证明原因与范围并明确审批。

## 独立原生 UI 测试

### macOS

仅在改动窗口入口或系统文件选择器时补跑冒烟；曲库数据与原生双栏优先在宿主验证。

```sh
xcodebuild -project HappyPianist.xcodeproj -scheme HappyPianistMacUITests \
  -destination 'platform=macOS' -parallel-testing-enabled NO \
  HAPPYPIANIST_MAC_BUNDLE_IDENTIFIER=com.chiimagnus.HappyPianistMac.UIAcceptance test
```

### visionOS

仅在用户重新授权 visionOS 验收后执行。
选择专用 visionOS 27.2 Simulator，将其 UUID 赋给 `UDID`，不污染日常曲库或窗口状态。

```sh
make test:simulator SCHEME=HappyPianistAVPUITests SIMULATOR_ID="$UDID" \
  SIMULATOR_RESULT_BUNDLE=.build/TestResults/HappyPianistAVPUITests.xcresult
```

曲库默认未连接。把测试谱及同版演奏文件放进隔离的测试目录，再用系统选择器连接它，不用真实用户曲库。
以 `TEST_RUNNER_HAPPYPIANIST_UI_RECITAL_TITLE` 传入测试曲谱的库内标题，以
`TEST_RUNNER_HAPPYPIANIST_UI_RECITAL_RENDERED_SECONDS` 传入该归档的预期音频时长（整数秒）。
测试曲至少有两小节，录制专项需要实际覆盖 16–24 秒。
另在测试目录放入[未附演奏版本的 Petzold 夹具](../Tools/Testing/Fixtures/petzold-menuet-bwv-anh114/petzold-menuet-bwv-anh114.musicxml)。
沿真实曲库、系统控件和稳定 Accessibility Identifier 操作。
核对双栏切换曲谱时列表仍可操作、详情即时更新且不打开舞台，再验证播放／暂停／seek／重播、谱面与琴键、窗口进出、恢复及资源释放；
不能用虚构演出状态、固定坐标或底层断言代替真实导航。无演奏版本的夹具按实际谱面身份核对，不遍历用户曲库。
文件提供方的取回、冷启动授权恢复与撤权后的重连需要实际设备验证；通编不证明这些行为。

## 证据选择与录像

| 行为 | 证据 |
| --- | --- |
| 静态外观、布局、可操作性 | 实际截图、AX、前后状态 |
| 音乐规则、几何、接触与碰撞 | 同版实际数据、数值测试与真实表面 |
| 连续手势、动作、播放与同步 | 结构化时序，必要区间的原始音画 |
| 性能与资源 | 同条件 trace、响应、帧时间、内存及关闭后资源 |
| 演出观感与播放 | [同版原速整曲预览](#whole-motion-preview) |

优先使用能证明真实结果的最低成本证据，不为静态检查或每个候选录整曲。
性能优先在不录像时测量；录像帧率不等于 GPU 帧时间。
保留必要原件、真实失败及版本身份，不重复归档可重建结果。

### Roamer 取景与录制

Vision Pro Simulator 的交互操作统一使用 Roamer。使用已启动的专用 27.2 设备，准备同级 `../Roamer`
源码、对应 CLI／SDK、Python 3；录制验证还需 ffmpeg／ffprobe。

```sh
bash Tools/Testing/test-roamer.sh "$UDID" viewpoints
HAPPYPIANIST_UI_RECITAL_SCORE="/path/to/score.musicxml" \
HAPPYPIANIST_UI_RECITAL_PERFORMANCE="/path/to/version.hpperformance" \
bash Tools/Testing/test-roamer.sh "$UDID" recording
bash Tools/Testing/test-roamer.sh "$UDID" spatial
bash Tools/Testing/test-roamer.sh "$UDID" notation
```

`UDID` 为已核对的专用设备。启动器负责同源构建、宿主管理、测试与附件导出。
固定 Roamer 版本使用 `ROAMER_TEST_REVISION`；结果见 `.build/TestResults/roamer.*/` 的 `run.exit`、
xcresult、原始附件、取证和构建身份。
普通 UI 测试和正式 App 不依赖 Roamer。

### 取景与证据

参考位姿由 [RecitalUITests.swift](../HappyPianistAVPUITests/RecitalUITests.swift) 维护；
实际设备、窗口或尺寸改变后重新校准。
只移动观察者，逐项确认全景、手键、俯视和脚踏板是否真实可见；先播放再固定录制位姿，结束后交还相机。
验证实际进度拖动、Scene、播放与暂停、相机恢复；定位失败保留原图和 ROI，不猜点。
录制使用同目录曲谱和唯一标题的演奏版本。通过 App 最后一次成功准备的记录核对文件摘要；
[验证器](../Tools/Testing/verify-roamer-recordings.py) 再核对实际琴键资产、源 CAF、原始 PCM、
四个视角和同乐段对齐。声音相同不代表选中了同一个演奏版本。
无设备可运行 `python3 Tools/Testing/test-verify-roamer-recordings.py` 验证文件绑定和版本拒绝，
不能代替真实取景、录制或同步验收。

<a id="fingering-pedal-review"></a>
## 指法与踏板的整曲验收

以同一曲谱对照原版和候选，核对整曲两手用指、机械按松、踏板、实际声音及琴键。
保留原谱明确指法、踏板与音符时值，不为推断出的踏板提前松键或新增重击；没有合适位置可不新增踏板。
验证指法与踏板是否一起参与选择，而非先锁定指法再补踏板。
在同一窗口分别由左手、右手或双手触发，均只计一次、发一组踩放；反复展开后的各次窗口独立。
通过真实曲库发现并冷读当前联评版本，检查文件标签或冻结计划与现行规则不符时不会进入播放。
合成夹具只验证因果，不代替真实整曲听评；此项通过不代表人物动作通过。

本机整曲保真回归可向 Mac 宿主传入 `TEST_RUNNER_HAPPYPIANIST_JOINT_WHOLE_FIXTURES`，
提供配对的同谱演奏版本；此回归核整曲原谱、所有实体键与原踏板、会话准备播放及独立采样文件，不自动写回输入目录。

<a id="r1-quality"></a>
## 完整演出验收

### 人物动作开发与验收

- 发现一处异常，先在整曲和其他曲目中查有没有同类问题，追到共用的动作机制再改。用局部片段复现和反证，不为某首曲或某个小节加特例。
- 同一算法修正要复查曲首、曲中和曲尾，覆盖近音换指、实际跨区、同手和跨手的持音与新按键重叠。
  既复测已知失败，也保护原本自然的动作；至少再用一首不同织体的真实曲目做回归。
- 用 [SKY-Piano 真人样本](../Tools/Testing/native-motion-research.md#真人参考对照)对照准备时机和手部动作，
  不用动捕标记替代林秋指腹的触键证据。
- 优先生成同一条连续的整曲动作，再处理局部精度；未生成区间[不用旧轨或静止姿态填补](../AGENTS.md#开发前)。

<a id="whole-motion-preview"></a>
#### 双手整曲验收

按键准确和原速观感都通过才交付。普通音应由计划手指落到正确键面并按住应持区间，不能用亮键或声音代替触键。
允许人眼不明显的指腹偏差，以及大跨距里短暂的闲指擦碰；不豁免主奏指漏按、持续错键、明显穿键或提前离键。
按模型的实测可达域、在持键和可用换位时间解释跨距，不按音程名称自动放行。

- 冻结原谱及同版演奏计划，以 K.2 与巴赫《二部创意曲》第 8 首的不同织体做前后对照。
  候选只改动作，不改声音、键钟或踏板。若查明指法本身不可达，只能另出明确版本并保留原计划对照。
- Mac 用所需模型的 `R1_STAGE_CONFIGURATION` 构建，再运行 `RecitalLinQiuWholePreviewStudyTests`，
  向宿主提供原谱、同谱无动作的演奏文件和空的输出路径
  （`HAPPYPIANIST_PERFORMER_MOTION_SCORE`、`HAPPYPIANIST_PERFORMER_MOTION_PLAN`、`LINQIU_WHOLE_PREVIEW_DESTINATION`）。
  支持 MusicXML 和 MXL；保留按、击、松键时点，以较疏的采样生成同版观感预览，再从输出目录重载并启动播放。
  用独立双手配置生成研究候选，不套用全身版；能冷读、包含机械事件不等于已按准。
- 对回读姿态做[离线指腹测量](#离线指腹测量)，用音符出现身份核对计划手、指、键及按持松时序；
  分开记录按准、错键、悬空、提前离键、邻键穿入和未测。检查首触、击弦、持键、回弹和快速复奏，
  分开看正常换指、大跳、和弦、持音交接、黑白键边及双手避让，避免平均值掩盖连续失误。
- 在 Mac 曲库打开同一份文件，原速有声从头到尾审看；遮挡处补侧视，记录可定位时码。
  慢放、截图和局部通过不能代替整曲观感。通过后将原谱与配对动作集中在本机 `Resources/Music/`，
  复核交付件与被审看的版本相同；不随 App 装配或提交私有曲谱与动作。
- 前臂可以斜向琴键，手掌和长指通常仍朝向琴键纵深，不应长时间跟着前臂一起斜向键盘侧边。
  跨指或大跳时可短暂转向，落位后自然朝向所弹键区，不把腕锁在固定角度。
  对照实际按键、持音和换位时的蒙皮掌面与琴键面，再看闲指弧度；单个腕骨角度或待机姿势不代表演奏手型。
  闲指的自然下垂相对掌面判断；近键准备、实际触键及跨区时允许按职责伸展。
  闲指按指尖下方实际键帽让位，空隙不抬指。

| 质量门 | 必需证据 |
| --- | --- |
| 音乐 | 合法真实曲谱、准确音高、节奏、声部、力度、踏板、奏法及专业听评 |
| 动作 | [同版按键与原速整曲审看](#whole-motion-preview)；严格几何残差另报，不能用它代替观感 |
| 播放 | Mac 整曲音画同步、实际帧更新及资源释放；Vision Pro 的真实尺度及舒适度只在恢复该平台验收时另查 |

CG-001 要求合法多 exporter corpus、实际音频输出及钢琴家盲评；缺失语料或参与者授权时保持未验，不以合成夹具替代。当前输出在 Mac 验证。
程序参考演奏不等于专家标注，研究候选不等于正式演出。

### 指法与机械事件

联合双手规划覆盖八度、轮指、跨指、和弦、持音中另指触键、大跳、黑白键及速度边界。
200 mm 工程跨度与 20 mm 中性指偏移不是人体极限。腕部 2.5 m/s、6 rad/s 及手指 12 rad/s 是求解回归边界；其中 1.25× 是工程校核倍率，不是 App 播放档位。
以真实连续可达性反馈指法，区分预算耗尽、离散冲突与实际不可达。

[同一物理计划](architecture.md#r1-欣赏归档与播放)保留触键开始、击弦、开始松键、完全松键四个机械边界及其它持音指。
键深按实际正时长经过 0→1→0，完全松键保留零键深见证与下一次触键身份；不倒放姿态、不截短仍在延续的持有者。
释奏调整只通过明确演奏版或配置，保留原始时值及 MusicXML release 偏移（含零）。
腕部可在持键期间协调移动。检查实际解码轨迹的连续性与峰速，并查最后一段持键和松键时点；不要只看作者节点、松键后的画面。
分别检查旧键是否早离、新键是否迟到、邻键是否穿入、对侧音头是否保住；不能拿一项改善抵消另一项回退。
按同一次动作跟完准备、首触、击底与后续承键；首触合格不代表该手型能压完整键程。
若原节点通过而回读失败，先核对实际键深与骨骼插值在同一时刻的差异，再区分承重指、闲指、邻键和对侧的职责。
用相同的手指、琴键和时钟比较真实近姿与远姿：近处不应被拉动整臂；远处应及时移动，并保住还在持续的旧支承。
只测试静止或无目标，不足以证明近处真的能局部换指。

### 原生绑定与入场

以真实原生模型建立关节轴、材料区域、蒙皮及形态映射。
可信合同只允许明确列出的 `anatomicalParent` 父级补偿平移，按 SLERP 后父姿态及静止偏移重建；
根与其它局部平移、全部 scale 固定。
2 µm 是 Float 转换误差门，不是触键或穿透容差。

入场分别核对实际原生输出和序列化重建的完整表面、Core／Float 差异与最低高度。
旧准备探针入场失败时不得进入触键搜索，准备步不计演出帧。全手最低高度、准备残差及求解终止原因不替代实际几何门。
[事件关节求解](../Tools/Testing/native-motion-research.md)先生成角度候选，按原生表面与实际回读逐窗复验，不跨失败或缺失区间。
固定通道通过不证明动态形变、自然域或 GPU 结果。

### 真实皮肤接触与手部素材

以同版实际变形后的指腹和有限键帽为准，不以骨点替代。十指区域由未形变绑定、掌侧几何及静态材料邻接确定，
保留原部件／面／顶点身份，不因求解失败换验收区域。下表的固定接触距离和穿深仅用于诊断，不作产品阈值。

| 项目 | 取证或诊断 |
| --- | --- |
| 原生几何 | 同次捕获原拓扑、顶点、法线、形态、原序蒙皮槽（含零权重）、骨骼、inverse bind 及局部变换 |
| 触键 | 距离 ≤ 0.4 mm、有限帽内、法线相对且通过穿深门；切向偏好不抵消违例 |
| 键体 | 全手原面与 88 个完整闭合键体，含侧壁与倒角；严格 0.05 mm 穿深门为琴键局部 +Y 首次退出长度，不等于三维最短距离 |
| 触及琴身 | 原生离线测量另记录手部与琴键前木条（Key Slip）的原始面交叉，只覆盖采样时刻的这两组表面，不包含其余琴壳、前臂或身体 |
| 自碰 | 区分共享焊缝、严格交叉、面积重叠和边界接触；若同手外观层与皮肤在来源静姿已搭接，记录相同的原面配对，不把既有搭接当成新碰撞；新相交、双手、裸皮与对琴碰撞不豁免 |
| 连续与自然度 | 实际解码路径的持键、松键、邻键、闲置手指、踏板、鞋底、关节域、形变与速度；原始边长、绝对伸长、折面及画面共同判断 |

琴键前木条缺失、重名或无法读取时，原生离线动作生成报错，不记作无碰撞。
这项取证不改变 88 个键体判据、求解权重、原有验收门或 App 播放。
使用精确比较或保守外舍入的完整面界；退化、接缝歧义、预算耗尽与未证情况保留未决。显示舍入不决定通过。
单帧 clear 不证明手没有完全进入实体，也不证明手—身体、帧间或 GPU 安全。权重或标定变化须重验原面，先校准黑键偏心、白键后颈和真实键体。

数值候选要按原生完整 Float 表面及键体复验：软偏好不能新增物理违例，不能证实的情况保持未决。
归因到某根手指前，从发生碰撞的原始面沿蒙皮绑定核对骨骼，再核对它当时在按、持、松键还是未参与；不能用动作归档的数组下标直接取骨名。
步长、预算及内部检查见[求解代码](../Shared/Recital/Motion/RecitalNativeMotionGeneration.swift)；QP 成功、局部加速及数值候选资格不等于演奏验收。

### 测试入口

自动回归分开记录：曲库冷读、音响和琴键时序必须保持原样；严格触键、穿透和帧间采样给出独立几何诊断。
不为放行候选而放宽严格诊断断言；以[双手交付门](#whole-motion-preview)判断诊断是否构成实演缺陷。
没有复看原速有声整曲时，观感标为未验；播放采样须注明范围，不能用端点或中点断言区间全部安全。

`swift test --package-path Packages/PianoPerformance --filter PianoHandSurfaceConstraintsTests`
验证实际原面的交叉、键体内部、接缝、归因及取消。夹具随测试包加载，不构建曲谱准备、记谱或宿主 App。

`swift test --package-path Packages/PianoPerformance --filter PianoHandFullModelIntegrationTests`
验证原面归属、独立块及全局拒绝；需要试探记录时将 `HAPPY_PIANIST_FULL_MODEL_TRACE_DIR` 指向本轮独占目录。
`RecitalPianoContactSurfaceTests`、`RecitalNativeHandRigTests`、`RecitalSkinSurfaceTests`、
`RecitalNativeImportContractTests` 验证实际原生资产、完整网格、绑定及异常输入。
键面验证覆盖全部 88 键的零、半、满键深及非法几何；原生姿态核对固定通道、解剖补偿、实际蒙皮及坏端点拒绝。
可将 `HAPPYPIANIST_NATIVE_PAD_OUTPUT` 指向新 JSON 路径取固定材料区域证据。
生成与检查点复验见[原生动作运行手册](../Tools/Testing/native-motion-research.md)。

### 离线指腹测量

在 Mac 宿主运行 `RecitalTouchExportTests/exportLinkedMotion()`。
给测试进程设置 `HP_TOUCH_SCORE` 与 `HP_TOUCH_PERFORMANCE`，指向同目录的原谱和含人物动作的 `.hpperformance`。
默认测动作的实际区间；用 `HP_TOUCH_FROM` 和 `HP_TOUCH_THROUGH` 同时指定其中一段（秒）。
`TOUCH_OUTPUT` 指向离线报告，含演奏包与动作身份、解码端点和中点采样，以及按物理音归并的击键、持键和松键证据。
没有记录的边界是未测；已测但没有目标键证据的边界不是通过。无计划指法只留原始观测，不推测手指。
按[皮肤接触诊断](#真实皮肤接触与手部素材)解读样本；若需[独立按键观察](../Tools/Testing/native-motion-research.md#独立观察按键)，设置 `HP_TOUCH_STRIKES=1`。
离散测量不保证连续路径，也不代替[木条检查](#mac-motion-host)。测到空帧不等于该段没测量。

### 手部建模素材

`bothPackagedHandRigsMatchTheAuthoredSkeletonContract` 核对左右手 USD 的 21 个关节、静止绑定与朝向。
建模素材通过不证明真实演奏触键。

### 原生欣赏

从实际曲库打开同版演出，完成播放和返回；本机验收走 Mac 舞台，Vision Pro 的 Volume 另验。
分别验收：

- 音乐与时钟：实际音源、非零 seek、暂停／恢复、自然结束、重播、尾音、路由变化及无残留发声；
  真实 HAL 改变、系统失活及路由恢复不能以模拟通知替代；记录原设备值并在成功或失败后恢复。
  破音须区分源 PCM 削波与实时 I/O 超载，保留实际时间对齐音频和告警。
  同一会话切换指法或动作版本时，相同 MIDI、时长、分轨和音源复用上一份渲染，但新版本从头开始。
  音轨有变化或临时文件被清理时重新渲染；关闭欣赏会话后释放临时音频。
- 舞台与窗口：两份双文件曲目换曲后保留同一舞台，关闭后释放；另在实机核对尺寸、位置、吸附、控件及异步回调隔离。
- 资产与动作：核对真实绑定、非空动作及错配拒绝。局部动作区间外应恢复人物原姿，原谱声音与琴键不停。
  静态舞台与音乐通过不等于人物演出通过；触键另做[离线测量](#离线指腹测量)。
- 正式质量：[完整演出验收](#r1-quality)同时核对音乐、动作与播放。

<a id="mac-asset-probes"></a>
#### Mac 资产与相机探针

先按 [Mac 构建](configuration.md#mac-recital) 生成 Release 包（不必安装）。
在仓库根目录、同一终端运行以下探针：钢琴探针不链接 App；相机探针使用完整林秋主模型，验证视角、变焦及鼠标与键盘输入。

```sh
stage="$PWD/.build/mac-local-release/Build/Products/Release/HappyPianistMac.app/Contents/Resources/R1Stage.bundle"
mkdir -p .build/piano-stage
xcrun swiftc -swift-version 6 -parse-as-library -target arm64-apple-macos27.2 \
  -sdk "$(xcrun --sdk macosx --show-sdk-path)" \
  Shared/PianoStage/PianoGeometry.swift Shared/PianoStage/GrandPiano.swift \
  Tools/Build/test-piano-stage.swift -o .build/piano-stage/consumer &&
.build/piano-stage/consumer "$stage/Models/Piano/piano.usdz" "$stage/Piano/piano-geometry.json"
```

资产装配另由 `Tools/Build/test-install-recital-stage.py` 检查；
Blender 资产检查使用 `Tools/Performer/tests/test_piano_asset.py` 与 `--python-exit-code 1`。

```sh
mkdir -p .build/mac-camera
xcrun swiftc -swift-version 6 HappyPianistMac/RecitalHeadCamera.swift HappyPianistMac/RecitalCamera.swift \
  HappyPianistMac/RecitalCameraInput.swift \
  Tools/Build/test-recital-camera.swift -o .build/mac-camera/consumer &&
.build/mac-camera/consumer "$stage/Models/Performer/performer.usdz" "$stage/Models/Piano/piano.usdz"
```

再按[播放与视角](recital.md#播放与视角)确认默认第一人称可见双手和琴键，观众视角能近看演奏者和键盘。
保持拖拽并按 WASD，确认转向和移动可以同时进行；分别确认松键、失焦后停止移动。
舞台获焦时，←／→跳转而不移动相机；进度滑块或其它控件获焦时，保留系统键盘行为。
手动移动后重新选择当前视角，确认机位不变；切换到另一视角时重新取景，空格仍控制播放。
开启及关闭光柱各检查一次：按住的琴键应亮起并在松键后熄灭，跳转及重播不能留下旧亮键。

## 原生性能采样

固定实际设备、进程和二进制、配置、输入、观察位置及播放起点，隔离并行负载。

```sh
xcrun xctrace list devices
xcrun xctrace record --template "RealityKit Trace" \
  --device "$trace_device_name" --attach "$trace_app_pid" \
  --time-limit 30s --output "$trace_output"
xcrun xctrace export --input "$trace_output" --toc
```

Xcode 27.2 使用已核对的唯一设备显示名选择；核对真实 TOC、进程和采样区间。
分别解释 render server 帧与 App 子系统时间，不求和；RSS 采样不等于整个生命周期峰值。
Simulator 仅证明同环境表现，真机帧时间、延迟、功耗和舒适度单独验收。

## 结果与记录

每次记录源码／二进制／依赖、OS／设备、输入身份、命令与退出、执行范围、失败、未测及补验条件。
单轮数字、原始证据和失败记录留在本次验证结果中，不写进长期指南。
