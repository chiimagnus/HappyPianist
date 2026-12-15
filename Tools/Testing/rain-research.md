# Rain 原生动作研究运行手册

此入口仅用于获得授权的 R1 研究，不是正式演出验收。
恢复范围以 [R1 计划](../../.github/features/r1-recital-performer/plan-p1.md#p1-t22) 为准；
旧冻结源码、设备和缓存路径仅供追溯，不直接重跑。

## 准备

在独占的冻结源码副本中核对 Rain／钢琴资产、原生绑定、真实曲谱、演奏计划及依赖身份。
使用已核对的 visionOS 27.2 专用 Simulator，配置 `Tools/Build/stage-rain-research.json`。

将变量写入副本的 Scheme `TestAction.EnvironmentVariables`，
由 `RecitalNativeMotionGenerationTests.actualRainNativeGeneration()` 读取。

| 变量 | 用途 |
| --- | --- |
| `HAPPYPIANIST_RAIN_MOTION_MODE` | `probe`：准备与首音入口；`generate`：首窗连续时间格；`replay`：复验原检查点前态；`source-export`：导出已有相邻候选 |
| `HAPPYPIANIST_RAIN_MOTION_ITERATIONS` | 每次 solve 的上限 0–200；0 用于绑定与初态诊断 |
| `HAPPYPIANIST_RAIN_MOTION_OUTPUT` | 本轮独占的绝对输出目录，运行创建唯一 UUID 子目录 |
| `HAPPYPIANIST_RAIN_MOTION_SOURCE_CHECKPOINT` | replay／source-export：已停止追加的原 checkpoint.jsonl 绝对路径 |
| `HAPPYPIANIST_RAIN_MOTION_SOURCE_SHA256` | replay／source-export：原检查点完整 SHA-256 |
| `HAPPYPIANIST_RAIN_MOTION_SAMPLE_RECORDS` | replay：逗号分隔的完整 sample 记录 index，零基，不是时间格序号或行号 |

## 执行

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
| generate | 报告、顺序追加的检查点及恢复摘要；端点 probe 不代表整窗连续路径 |
| replay | `RAIN_NATIVE_REPLAY_STARTED`／`RAIN_NATIVE_REPLAY_COMPLETE`、replay-source.json 和每格 replay-native-record-ID.json；核对原 Attempt 前态、材料身份与实际 TRS，不拼接发布或自动续算 |
| source-export | `RAIN_NATIVE_SOURCE_EXPORT_STARTED`／`RAIN_NATIVE_SOURCE_EXPORT_COMPLETE` 与 `RAIN_NATIVE_RESEARCH_CLIPS`；原报告逐字一致，来源、范围、拒绝与新增数可追溯，不执行新 solve |

检查点恢复摘要不等于自动续算；acceptedUpdate 只是数值候选资格。原约束行残差不是完整原生表面穿透测量；
完整表面、候选资格及真实原生写出须独立核验。保留真实最后接受步及已记录试探，不将缺失记录解释为零或通过。

## 研究动作预览

source-export 只连接原时间格中相邻且有效的真实候选，保留断格、孤点、取消及未算范围。
motion-N.json 的来源哈希对应报告字节，而非检查点。

将实际候选保存到副本 `Resources/Music/<曲目>/motions/<版本>/motion.json`，
运行 `python3 Tools/PerformanceExport/register_research_motion.py <motion路径>`。
核对 bundle 确实含该候选及逐字身份；定向运行 `RecitalStageHandoffTests.stageSurvivesSongAndMotionBindingAndWindowHandoff()`，
确认实际进入候选，再通过 Roamer 验证播放、暂停、seek、切换与关闭。

首／中／尾加载验证不能代替几何中点或 GPU 观察。Debug 研究候选必须明确实际范围及接触残差，不能提升为正式完整动作。
保存命令、退出码、源码及输入身份、xcresult、报告与失败证据至对应 Feature 的 research/，不追加到长期测试指南。
