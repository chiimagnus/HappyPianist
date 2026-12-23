# 原生动作研究运行手册

本页用于复现实验和解读诊断，不代替[完整演出验收](../../docs/testing.md#r1-quality)。
日常使用 [Mac 动作宿主](../../docs/testing.md#mac-motion-host)，生成、回放和几何诊断使用各自的测试入口。

## Vision Pro 冻结研究

仅在明确恢复 Vision Pro 验收后使用以下流程。选择专用 visionOS 27.2 Simulator；
在独占源码副本中核对模型、钢琴、绑定、原谱、计划及依赖。复现历史实验用原版本和冻结输入，不换现行素材补齐。

### 准备

将变量写入副本的 Scheme `TestAction.EnvironmentVariables`，也可在 `build-for-testing` 后
复制同目录 `.xctestrun`，只给 `HappyPianistAVPTests` 的 `EnvironmentVariables` 注入变量，再 `test-without-building`。
由 `RecitalNativeMotionGenerationTests.actualBundledPerformerGeneration()` 读取。不改共享 Scheme。

| 变量 | 用途 |
| --- | --- |
| `HAPPYPIANIST_NATIVE_MOTION_MODE` | `generate`：事件关节求解；`probe`：准备与首音诊断 |
| `HAPPYPIANIST_TEST_RECITAL_ROOT` | 测试专用归档目录，含 `catalog.json`。App 不预载曲目。 |
| `HAPPYPIANIST_NATIVE_MOTION_MANIFEST` | 多曲归档时指定相对 manifest 路径；单曲时可省略。 |
| `HAPPYPIANIST_NATIVE_MOTION_THROUGH` | 完全松开即截止的物理音 ID。默认取首手、另一手、首手首次返回；无此结构时指定实际 ID |
| `HAPPYPIANIST_NATIVE_MOTION_RESEARCH_ROOT` | 可选，局部改指的独立档案根目录（绝对路径），以计划摘要为子目录；不与原始归档或输出目录重叠 |
| `HAPPYPIANIST_NATIVE_MOTION_ITERATIONS` | 仅旧求解器每次 0–200 次迭代；不控制事件求解 |
| `HAPPYPIANIST_NATIVE_MOTION_OUTPUT` | 本轮独占的绝对输出目录，运行创建唯一 UUID 子目录 |

### 执行

先设置 `HP_MOTION_DEVICE` 为设备 UUID，`HP_MOTION_RUN_ROOT` 为调用者拥有的现有构建目录。首次使用独立缓存；
同一冻结版本后续可复用已核对的构建缓存，每次另用新结果路径。

```sh
HP_MOTION_SOURCE="$PWD"
HP_MOTION_RUN="$(mktemp -d "${HP_MOTION_RUN_ROOT:?指定独占构建目录}/MotionProbe.XXXXXX")"
xcodebuild test -project "$HP_MOTION_SOURCE/HappyPianist.xcodeproj" \
  -scheme HappyPianistAVP -configuration Debug \
  -destination "platform=visionOS Simulator,id=$HP_MOTION_DEVICE" \
  -derivedDataPath "$HP_MOTION_RUN/DerivedData" \
  -clonedSourcePackagesDirPath "$HP_MOTION_RUN/SourcePackages" \
  -onlyUsePackageVersionsFromResolvedFile -skipPackageUpdates \
  -resultBundlePath "$HP_MOTION_RUN/probe.xcresult" \
  -parallel-testing-enabled NO -enableCodeCoverage NO \
  -test-timeouts-enabled YES \
  -default-test-execution-time-allowance 1920 \
  -maximum-test-execution-time-allowance 1920 \
  CODE_SIGNING_ALLOWED=NO ENABLE_TESTABILITY=YES \
  SWIFT_OPTIMIZATION_LEVEL=-O SWIFT_COMPILATION_MODE=wholemodule \
  GCC_OPTIMIZATION_LEVEL=3 \
  CLANG_MODULE_CACHE_PATH="$HP_MOTION_RUN/ModuleCache.noindex" \
  R1_STAGE_CONFIGURATION="$HP_MOTION_SOURCE/Resources/Performer/LinQiu/stage.json" \
  R1_STAGE_ASSET_ROOT="$HP_MOTION_SOURCE" \
  '-only-testing:HappyPianistAVPTests/RecitalNativeMotionGenerationTests/actualBundledPerformerGeneration()'
```

求解任务预算 1800 秒，测试上限 1920 秒，外层命令上限 3600 秒。按本轮授权预算执行；
保留取消前已写出的检查点，不补造动作或检查记录。

## 核验结果

| 模式 | 核验 |
| --- | --- |
| probe | `PERFORMER_NATIVE_GENERATION_REPORT`、`PERFORMER_NATIVE_BINDING_ROUND_TRIP`、`PERFORMER_NATIVE_RESEARCH_LOADER_DIAGNOSTIC`；准备姿态不计作触键或演奏帧 |
| generate | 原生演奏报告、检查点和拒绝记录。核对检查范围与实际 `motion-N.json` 的起止；没有连续证据就不导出 |

按[动作职责](../../docs/architecture.md#角色与演奏能力分离)区分掌路、指形和选路结果。
对照失败报告中的原生端点、解码中点与[实际皮肤接触证据](../../docs/testing.md#真实皮肤接触与手部素材)；
掌路支点和近似指腹残差是排序依据，不是触键通过。

`eventContext.solveSeconds` 含手部标定和关节拟合，不含舞台捕获、验证、导出；`endpointAuditSeconds` 和 `intervalAuditSeconds` 是两阶段各自的墙钟时长，不能和逐样本耗时混算。超时为协作退出，已开始的几何检查可能延后返回。

缺样、拒绝或未完成复验会切断连续段，不能借另一版本补齐。没有片段是有效的失败回执；有限采样不是全程无碰证明。检查点恢复摘要不等于续跑；`acceptedUpdate` 只标识数值候选。保留原约束与真实失败，不把缺记录当成零或通过。

## 研究动作预览

生成得到的 `motion-N.json` 是严格几何研究片段；它绑定原报告字节。旧检查点留作记录，要复现请用当时的源码。
不把局部研究段或严格触键结果当整曲观感。

使用同版计划封装的 `.hpperformance`，放在[已连接文件夹](../../docs/recital.md#曲谱资源库)中的原谱旁。
研究 JSON 不可单独播放；接受条件见[舞台与动作合同](../../docs/architecture.md#native-motion-contract)。
核对 App bundle 未包含候选，文件身份不匹配时拒绝；在实际测试平台核对播放、暂停、定位、切换与关闭。
恢复 Vision Pro 交互验收时，使用 [Roamer](../../docs/testing.md#roamer-取景与录制)。

首／中／尾加载验证不能代替几何中点或 GPU 观察。Debug 研究候选必须明确实际范围及接触残差，不能提升为正式完整动作。

### 生成 Mac 整曲候选

用林秋双手的 `R1_STAGE_CONFIGURATION` 准备 [Mac 宿主](../../docs/testing.md#mac-motion-host)，
运行 `RecitalLinQiuWholePreviewStudyTests/exportThenColdReadTheWholeCharacterPreview()`。

| 测试进程变量 | 输入 |
| --- | --- |
| `HAPPYPIANIST_PERFORMER_MOTION_SCORE` | MusicXML 或 MXL 原谱 |
| `HAPPYPIANIST_PERFORMER_MOTION_PLAN` | 原谱旁同版、无动作的 `.hpperformance` |
| `LINQIU_WHOLE_PREVIEW_DESTINATION` | 隔离宿主可写的空目录 |

测试用稀疏轨迹保留机械事件，输出原谱和动作并冷读播放。动作名用模型和本机生成日期、时间；同一分钟重名时精确到秒，不覆盖原件。
该入口不做严格几何复验；
输出交给[整曲验收](../../docs/testing.md#whole-motion-preview)，不更新原件或安装包。

排查错键时加 `LINQIU_WHOLE_PREVIEW_AUDIT=1`，输出 `motion-layer-audit.json`。
可以把同目录已测的动作包用作同版计划输入；仅在曲谱、计划、舞台、时间范围及作者动作摘要相同时，
报告才比较它的回放姿态。摘要不同时只分析新候选，不能据此归因旧包。
报告按物理音记录目标键深和指腹见证：关键帧区分求解材料点和转换后的原生蒙皮，内点使用实际回放插值。
若冷读姿态与待写姿态相同，则共用该次几何测量；否则另测。不以这份报告代替独立触键或整曲观感验收。

加 `LINQIU_WHOLE_PREVIEW_ROUTE_AUDIT=1` 输出 `gesture-route-audit.json`，跟踪候选的提出、尝试、留存和最终回溯。
报告在实际按／击／松时刻抽测触点；未试候选不是被拒，留存候选不是最终选中。
普通预览不以严格原面审查为发布门，抽测结果也不替代实际编码边验证。

加 `LINQIU_WHOLE_PREVIEW_FIT_AUDIT=1` 输出 `attack-fit-audit.json`，诊断开压及击弦的逐指拟合。
报告用同一收录掌位重放普通拟合；只有复现最终角度才同时记录限速前后的目标键帽读数。
这可以找出限速破坏触键的重放实例，不证明候选来源、碰撞通过或物理不可达。

## 原生测量反馈改指

只用于 Debug `localResearch`、`generate`、默认开窗。先对照同谱原版；没有发布段且已测到明确的手部冲突时，才从原计划重选自动指号。保留手别、原谱指法、键钟与踏板；快速复奏不拆组。若目标不唯一或接触证据不足，不生成替代动作。改指搜索无解或耗尽转移次数时保留原检查结果；重建基线失败、总耗时超限或取消仍中止本轮。

1. 指向独立的档案根目录。仅使用已有且身份匹配的冻结计划与清单；缺档时停止，不从其他曲目或旧数据补造。
2. 对照原窗报告和 `focused-<摘要>` 下两份扩窗报告，核对改指事件、`verified-splice.json` 与 `dense-gaps.json`。既有通过点和边不得回退；以真实播放器轨迹检查接缝及发布段各边的 256 等分。有拒绝或缺测时不得拿另一计划的动作填补。
3. 只在新副本中装配匹配的计划与演奏清单，其余曲目不动；按上节从外部加载新动作并验证错配拒绝。静态预览不装载原生动作，密采样通过不等于连续无碰或整曲通过。

按[测试记录要求](../../docs/testing.md#结果与记录)保存本次结果，不写入长期指南。

## 真人参考对照

真人动捕用于对照腕掌预备、近音换指、远距横移和持键交接，不替代人物求解或触键证据。
例如 [SKY-Piano Explorer](https://joonhyungbae.github.io/skypiano/explorer/) 的公开样本可与实弹 MIDI 对读；
核对实际导出流的采样率、指法标签覆盖、时钟与 MIDI 是否量化，而不是沿用论文采集设备的精度。
相对同一击键时刻量位移，以白键宽度归一；缺失动捕不补值。
持键重叠、已松键和同手和弦分开看。指甲标记、林秋骨点和实际指腹不得混作同一种测量。
记录外部样本身份、选段和排除条件，原始数据不入库或打包；
要据此改动作，再回到[同版原速整曲预览](../../docs/testing.md#whole-motion-preview)和林秋的实体键面复验。

### 简化指腹的对照

若求解的几何成本值得优化，可试从真实蒙皮标定的骨局部偏移和有限指腹范围；不要用固定的世界竖直偏移代替指节转动。
用同一批伸屈、黑白键边缘和跨距姿态比较代理与原始蒙皮的漏判、误判及耗时。
未经对照的代理只用于研究；最终验收仍用[实际解码蒙皮与实体键](../../docs/testing.md#真实皮肤接触与手部素材)。

## 独立观察按键

从[离线指腹测量](../../docs/testing.md#离线指腹测量)的同版双文件运行，启用 `HP_TOUCH_STRIKES=1`。
`STRIKE_OUTPUT` 指向单独的离线报告，不注册到 App。
探针用实际回放的离散蒙皮、同一原始材料点及有限键面的零／满行程，独立观察下降和回弹，不输入谱面驱动的键深。
指节过渡按实际解剖父骨计算，不把原生写入骨的补偿转角计成指速。
同一指、多顶点的片段不是音符或重击计数；报告不证明持续接触、峰速或完整演奏通过。
