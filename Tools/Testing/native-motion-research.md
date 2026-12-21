# 原生动作研究运行手册

本页说明如何研究、复现和诊断当前演奏者的原生动作，不能代替[完整演出验收](../../docs/testing.md#r1-quality)。
旧冻结源码、设备和缓存仅供追溯。

## 准备

在独占的冻结源码副本中核对 人物／钢琴资产、原生绑定、真实曲谱、演奏计划及依赖身份。
当前默认用 [Mac Host](../../docs/testing.md#运行入口)。仅在用户明确恢复 Vision Pro 验收后，
才用下文的 visionOS 27.2 专用 Simulator 与 `Resources/Performer/LinQiu/stage.json`。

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

## 执行

以下是 Vision Pro Simulator 复现命令，仅在用户明确恢复该平台验收后执行。
Mac Host 是独立入口，不把下列命令换个平台名称当作等效求解。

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

生成沿用整曲音乐和琴键时序，不另改指派。琴键下行、持键需要对应手指真实支承；松键后手指可离开，琴键仍按原时序回升。
先选掌路，再求局部指动作。仍由一指承重时，可以围绕它在有限键帽上的支点转运整只手，为下一指准备，但不能提前压键。允许手自然张开，不预设统一弯曲角。支点只是选路依据，不是触键证据。
在同一支承区间内向同一目标预备时，从该段起始掌位按乐曲时间插值，不把每次观察的相位再次叠到上一掌位。
相邻掌路共用接头速度；同指同键的短回弹沿原掌路经过，不重新摆掌。
相邻姿态必须同时通过速限、两个原生端点和播放器插值中点，才能连入掌路；检查包含持键、键体、手部蒙皮和前木条。找不到连续路线时，报告阻断的曲段和采样边，不用拒绝的姿态继续求解。
预备、持键与松键由同一个作者编排；最终检查只复验选定姿态。
选路先比较已按、应持的键上显著的支承偏差，再比较手型和下一音的到达成本。
这里用校准指腹与键帽的近似误差排序，不把误差小当作蒙皮通过。
具体采样见[原生动作生成](../../Shared/Recital/Motion/RecitalNativeMotionGeneration.swift)，几何证据见[皮肤接触诊断](../../docs/testing.md#真实皮肤接触与手部素材)。

`eventContext.solveSeconds` 含手部标定和关节拟合，不含舞台捕获、验证、导出；`endpointAuditSeconds` 和 `intervalAuditSeconds` 是两阶段各自的墙钟时长，不能和逐样本耗时混算。超时为协作退出，已开始的几何检查可能延后返回。

缺样、拒绝或未完成复验会切断连续段，不能借另一版本补齐。没有片段是有效的失败回执；有限采样不是全程无碰证明。检查点恢复摘要不等于续跑；`acceptedUpdate` 只标识数值候选。保留原约束与真实失败，不把缺记录当成零或通过。

## 研究动作预览

生成得到的 `motion-N.json` 是严格几何研究片段；它绑定原报告字节。旧检查点留作记录，要复现请用当时的源码。
[整曲观感预览](../../docs/testing.md#whole-motion-preview)另用完整新候选验收，不把局部研究段或严格触键结果当整曲观感。

按[运行时动作](../../docs/configuration.md#运行时动作)将候选与同版演奏计划封入 `.hpperformance`，放在[已连接文件夹](../../docs/configuration.md#曲谱资源库)中的原谱旁。研究 JSON 不可单独播放。
核对 App bundle 未包含候选，文件身份不匹配时拒绝；在实际测试平台核对播放、暂停、定位、切换与关闭。
恢复 Vision Pro 交互验收时，使用 [Roamer](../../docs/testing.md#roamer-取景与录制)。

首／中／尾加载验证不能代替几何中点或 GPU 观察。Debug 研究候选必须明确实际范围及接触残差，不能提升为正式完整动作。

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

## 独立观察按键

从[离线指腹测量](../../docs/testing.md#离线指腹测量)的同版双文件运行，启用 `HP_TOUCH_STRIKES=1`。
`STRIKE_OUTPUT` 指向单独的离线报告，不注册到 App。
探针用实际回放的离散蒙皮、同一原始材料点及有限键面的零／满行程，独立观察下降和回弹，不输入谱面驱动的键深。
指节过渡按实际解剖父骨计算，不把原生写入骨的补偿转角计成指速。
同一指、多顶点的片段不是音符或重击计数；报告不证明持续接触、峰速或完整演奏通过。
