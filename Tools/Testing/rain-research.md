# Rain 原生动作研究运行手册

本页说明如何研究、复现和诊断 Rain 的原生动作，不能代替[完整演出验收](../../docs/testing.md#r1-quality)。
旧冻结源码、设备和缓存仅供追溯。

## 准备

在独占的冻结源码副本中核对 Rain／钢琴资产、原生绑定、真实曲谱、演奏计划及依赖身份。
当前默认用 [Mac Host](../../docs/testing.md#运行入口)。仅在用户明确恢复 Vision Pro 验收后，
才用下文的 visionOS 27.2 专用 Simulator 与 `Tools/Build/stage-rain-research.json`。

将变量写入副本的 Scheme `TestAction.EnvironmentVariables`，也可在 `build-for-testing` 后
复制同目录 `.xctestrun`，只给 `HappyPianistAVPTests` 的 `EnvironmentVariables` 注入变量，再 `test-without-building`。
由 `RecitalNativeMotionGenerationTests.actualRainNativeGeneration()` 读取。不改共享 Scheme。

| 变量 | 用途 |
| --- | --- |
| `HAPPYPIANIST_RAIN_MOTION_MODE` | `generate`：事件关节求解；`probe`：准备与首音诊断；`replay`：旧记录复验；`source-export`：仅导出首音前准备姿态 |
| `HAPPYPIANIST_TEST_RECITAL_ROOT` | 测试专用归档目录，含 `catalog.json`。App 不预载曲目。 |
| `HAPPYPIANIST_RAIN_MOTION_MANIFEST` | 多曲归档时指定相对 manifest 路径；单曲时可省略。 |
| `HAPPYPIANIST_RAIN_MOTION_THROUGH` | 完全松开即截止的物理音 ID。默认取首手、另一手、首手首次返回；无此结构时指定实际 ID |
| `HAPPYPIANIST_RAIN_MOTION_RESEARCH_ROOT` | 可选，局部改指的独立档案根目录（绝对路径），以计划摘要为子目录；不与原始归档或输出目录重叠 |
| `HAPPYPIANIST_RAIN_MOTION_ITERATIONS` | 仅旧求解器每次 0–200 次迭代；不控制事件求解 |
| `HAPPYPIANIST_RAIN_MOTION_OUTPUT` | 本轮独占的绝对输出目录，运行创建唯一 UUID 子目录 |
| `HAPPYPIANIST_RAIN_MOTION_SOURCE_CHECKPOINT` | replay／source-export：已停止追加的原 checkpoint.jsonl 绝对路径 |
| `HAPPYPIANIST_RAIN_MOTION_SOURCE_SHA256` | replay／source-export：原检查点完整 SHA-256 |
| `HAPPYPIANIST_RAIN_MOTION_SAMPLE_RECORDS` | replay：逗号分隔的原记录 `index`，必须为正整数；0 是 header，不填时间格或编辑器行号 |

## 执行

以下是 Vision Pro Simulator 复现命令，仅在用户明确恢复该平台验收后执行。
Mac Host 是独立入口，不把下列命令换个平台名称当作等效求解。

先设置 `HP_RAIN_DEVICE` 为设备 UUID，`HP_RAIN_RUN_ROOT` 为调用者拥有的现有构建目录。首次使用独立缓存；
同一冻结版本后续可复用已核对的构建缓存，每次另用新结果路径。

```sh
HP_RAIN_SOURCE="$PWD"
HP_RAIN_RUN="$(mktemp -d "${HP_RAIN_RUN_ROOT:?指定独占构建目录}/RainProbe.XXXXXX")"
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

求解任务预算 1800 秒，测试上限 1920 秒，外层命令上限 3600 秒。按本轮授权预算执行；
取消后保留真实完成前缀，不补造未完成记录。

## 核验结果

| 模式 | 核验 |
| --- | --- |
| probe | `RAIN_NATIVE_GENERATION_REPORT`、`RAIN_NATIVE_BINDING_ROUND_TRIP`、`RAIN_NATIVE_RESEARCH_LOADER_DIAGNOSTIC`；准备姿态不计作触键或演奏帧 |
| generate | `native-event/v3` 报告、检查点、恢复摘要和拒绝记录。分别核对求解耗时、检查范围、实际 `motion-N.json` 数量与起止 |
| replay | `RAIN_NATIVE_REPLAY_STARTED`／`RAIN_NATIVE_REPLAY_COMPLETE`、replay-source.json 和每格 replay-native-record-ID.json；核对原 Attempt 前态、材料身份与实际 TRS，不拼接发布或自动续算 |
| source-export | `RAIN_NATIVE_SOURCE_EXPORT_STARTED`／`RAIN_NATIVE_SOURCE_EXPORT_COMPLETE`；只接受首音前、无接触的检查点，`newSolverSamples` 和 `newGeometryAudits` 均为 0 |

生成以整曲的音乐和机械时钟为基准，不重写指派和时序。仅诊断当前整曲交付的阻塞：同版播放器回读姿态后验原生蒙皮、键体及边界，不把求解器残差算作接触证据。具体试探和采样由[原生动作生成代码](../../Shared/Recital/Motion/RecitalNativeMotionGeneration.swift)定义，几何证据按[皮肤接触诊断](../../docs/testing.md#真实皮肤接触与手部素材)解释。

`eventContext.solveSeconds` 含手部标定和关节拟合，不含舞台捕获、验证、导出；`endpointAuditSeconds` 和 `intervalAuditSeconds` 是两阶段各自的墙钟时长，不能和逐样本耗时混算。超时为协作退出，已开始的几何检查可能延后返回。

缺样、拒绝或未完成复验会切断连续段，不能借另一版本补齐。没有片段是有效的失败回执；有限采样不是全程无碰证明。检查点恢复摘要不等于续跑；`acceptedUpdate` 只标识数值候选。保留原约束与真实失败，不把缺记录当成零或通过。

## 研究动作预览

`source-export` 只提供准备姿态诊断，不导出演奏。生成得到的 `motion-N.json` 是研究片段；其来源哈希绑定原报告字节，而非检查点。

按[运行时动作](../../docs/configuration.md#运行时动作)将候选与同版演奏计划封入 `.hpperformance`，放在[已连接文件夹](../../docs/configuration.md#曲谱资源库)中的原谱旁。研究 JSON 不可单独播放。
核对 App bundle 未包含候选，文件身份不匹配时拒绝；在实际测试平台核对播放、暂停、定位、切换与关闭。
恢复 Vision Pro 交互验收时，使用 [Roamer](../../docs/testing.md#roamer-取景与录制)。

首／中／尾加载验证不能代替几何中点或 GPU 观察。Debug 研究候选必须明确实际范围及接触残差，不能提升为正式完整动作。

## 原生测量反馈改指

只用于 Debug `localResearch`、`generate`、默认开窗。先对照同谱原版；没有发布段且已测到明确的手部冲突时，才从原计划重选自动指号。保留手别、原谱指法、键钟与踏板；快速复奏不拆组。若目标不唯一或接触证据不足，不生成替代动作。改指搜索无解或耗尽转移次数时保留原检查结果；重建基线失败、总耗时超限或取消仍中止本轮。

1. 指向独立的档案根目录。缺档时，将 `pending-<摘要>.json` 作为 `PerformanceExport --recital-plan` 的 `--planning-configuration`，用同谱和舞台生成该探针专用的计划和 v4 清单，放在 `<摘要>/`。这是冻结研究档案，不是曲库格式；复跑可能请求另一组。
2. 对照原窗报告和 `focused-<摘要>` 下两份扩窗报告，核对改指事件、`verified-splice.json` 与 `dense-gaps.json`。既有通过点和边不得回退；以真实播放器轨迹检查接缝及发布段各边的 256 等分。有拒绝或缺测时不得拿另一计划的动作填补。
3. 只在新副本中装配匹配的计划与演奏清单，其余曲目不动；按上节从外部加载新动作并验证错配拒绝。静态预览不装载原生动作，密采样通过不等于连续无碰或整曲通过。

按[测试记录要求](../../docs/testing.md#结果与记录)保存本次结果，不写入长期指南。

## 独立观察按键

按[离线指腹测量](../../docs/testing.md#离线指腹测量)选择同版已注册动作，仅在测试进程启用 `HP_TOUCH_STRIKES=1`。
在新结果容器中以本次日志 `STRIKE_OUTPUT` 识别另存的 `-strikes.json`；关闭开关不新写或删除旁车，原触点文件不变。
该旁车不注册到 App。
探针用实际回放的离散蒙皮、同一原始材料点及有限键面的零／满行程，独立观察下降和回弹，不输入谱面驱动的键深。
指节过渡按实际解剖父骨计算，不把原生写入骨的补偿转角计成指速。
同一指、多顶点的片段不是音符或重击计数；报告不证明持续接触、峰速或完整演奏通过。
