# Rain 原生动作研究运行手册

此入口仅用于获得授权的 R1 研究，不是正式演出验收。
恢复范围以 [R1 计划](../../.github/features/r1-recital-performer/plan-p1.md#p1-t22) 为准；
旧冻结源码、设备和缓存路径仅供追溯，不直接重跑。

## 准备

在独占的冻结源码副本中核对 Rain／钢琴资产、原生绑定、真实曲谱、演奏计划及依赖身份。
使用已核对的 visionOS 27.2 专用 Simulator，配置 `Tools/Build/stage-rain-research.json`。

将变量写入副本的 Scheme `TestAction.EnvironmentVariables`，也可在 `build-for-testing` 后
复制同目录 `.xctestrun`，只给 `HappyPianistAVPTests` 的 `EnvironmentVariables` 注入变量，再 `test-without-building`。
由 `RecitalNativeMotionGenerationTests.actualRainNativeGeneration()` 读取。不改共享 Scheme。

| 变量 | 用途 |
| --- | --- |
| `HAPPYPIANIST_RAIN_MOTION_MODE` | `generate`：事件关节求解；`probe`：准备与首音诊断；`replay`、`source-export`：旧检查点复验与导出 |
| `HAPPYPIANIST_RAIN_MOTION_MANIFEST` | 曲库唯一的相对 manifest 路径，默认 `SeedScores/R1Reference/manifest.json`。不读外部路径 |
| `HAPPYPIANIST_RAIN_MOTION_THROUGH` | 完全松开即截止的物理音 ID。默认取首手、另一手、首手首次返回；无此结构时指定实际 ID |
| `HAPPYPIANIST_RAIN_MOTION_RESEARCH_ROOT` | 可选，局部改指的独立档案根目录（绝对路径），不与 App 资源或输出目录重叠 |
| `HAPPYPIANIST_RAIN_MOTION_ITERATIONS` | 仅旧求解器每次 0–200 次迭代；不控制事件求解 |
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
| generate | `native-event/v2` 报告、检查点、恢复摘要和拒绝记录。分别核对求解耗时、检查范围、实际 `motion-N.json` 数量与起止 |
| replay | `RAIN_NATIVE_REPLAY_STARTED`／`RAIN_NATIVE_REPLAY_COMPLETE`、replay-source.json 和每格 replay-native-record-ID.json；核对原 Attempt 前态、材料身份与实际 TRS，不拼接发布或自动续算 |
| source-export | `RAIN_NATIVE_SOURCE_EXPORT_STARTED`／`RAIN_NATIVE_SOURCE_EXPORT_COMPLETE` 与 `RAIN_NATIVE_RESEARCH_CLIPS`；原报告逐字一致，来源、范围、拒绝与新增数可追溯，不执行新 solve |

`generate` 使用整曲上下文，按机械边界、按下／抬起各八等分及相邻准备点布置关节目标，余隙最多 100 ms。
同一指持续按同一音时，若相邻两个落点同向偏离键面，联合修正四轴，分别检查两外侧及内部速度；掌指关节屈曲或侧摆到限时，另一轴仍可利用余速；仅没有按压、预备或离键目标的闲指可向自然间距避让。两步都只提议姿态，不改变指派和时钟，也不替代实面校核。
若一手开头含拇指的两三个白键同步压下、绕同一轴转动且初解漏触，先求满压支撑，再随键轴转动手腕；提前释放的单指独立退回。后续换指不重写原曲，所有候选段和补点均先检查关节及腕速，不能连续的边不发布。
`eventContext.solveSeconds` 计入手部标定与整曲关节拟合，不含舞台捕获、验证、导出；`budget` 为协作式时限，已开始的单次几何检查可能延迟退出。
只复算骨架和蒙皮时用 `PianoHandKinematics.pose`，与导数路径共用同一套关节次序及拇指修正，不为位置检查生成雅可比矩阵。
单指修正先核对轴顺序，再只取该指的四列导数。四列之外的关节仍参与正向姿态。
首窗端点与原始中点分批并行，按乐谱顺序单写检查点、补验及扣减预算。`endpointAuditSeconds`、`intervalAuditSeconds` 是最终报告两阶段各自的墙钟时长；逐样本耗时之和不是墙钟。
仅对请求窗口复验原生表面与局部 TRS 回读，端点均通过后再测同版播放器插值中点。
同一姿态须先解码回读。关节名、局部矩阵、模型变换与命名形变权重逐位一致时，记录 `reusedPreconversionReview`，同一帧只算一次相同蒙皮和几何；其余重新测量。
原生写出前后若一致检出同一持键指穿键，可在两侧通过的原姿态之间修正一个结点，或联解相邻两个侵入相同邻键的结点。三角面所有非零权重须归这个手指。配对时固定两端，只调该指四轴，逐边限速；按播放器插值回查，新增同指冲突面进入下轮，不可用穿入持键换取邻键净空。
白键和弦中，若一指松开而对手不动，或只有一手需在持续按键旁落拇指，则在前后通过点间重算这只手至多八个原格。先拟合松键或落键时刻，再分别贴合两侧键面。对手原样保留，不准跨手争键。双路姿态和每条边都有效才接受。
白键松开后，若原指仍侵入该键且两路冲突面都只属于它，就在下一通过点前按原时刻内插该指四轴，以指腹高度拟合一个掌指关节弧度。只核对这枚键唯一的离键指；同时松开别的键不影响判断。上抬时该指和该键都须空闲。其余 50 轴和时标不动，仍须原生端点与速度复验。所有原格修正段（含补点）还要逐边按播放器姿态做 256 等分，复查整手、对手和所有在按键；只查松开的手指会漏掉对手短暂离键。
仅限本地研究：预备指在落键前后穿键，且全部冲突面都只受该指驱动时，允许联合调整它、同手唯一持续持键指及腕臂。对手不得占用这两枚键。固定左锚及后续第三个通过点，最多重算中间两个通过点，原角记入 `originalSupportValues`。联立键面、指腹和相邻速率，必要时在失败边内加入三个等时结点。整个区间须经双路端点、播放器各边 256 等分复验，未全过则保留原状。
修正不移时、不串联。每个 `originalEventRejection` 保留原关节量和两路失败证据；修正端点及各边原生中点仍要独立过关，预读不写入检查点。
普通边与原格修正边的中点几何失败时，只在同段内试 1–3 个等时结点。若等角内插使腕臂超速，只在原臂角线段上重分配进度，再用更新后的腕姿拟合指腹。端点、时刻和速率上限不变；保留原失败，新增姿势的双路校核、子段中点及事件身份必须全过。
若中点穿入本指持续按住的键，可联解最多一手一指的两个补点，作用域限于该指蒙皮归属明确的三角面。试探时并行测量原生几何，仍按时间顺序累加偏差、登记冲突面和处理错误；取消或超时不采纳未完成的试探。随后按播放姿态并行检查每条子边的 64 等分。若只有一个补点轻微离帽且其它判据全过，最多修一次。再补齐 256 等分；只复用未改动边的相同采样，改动点及相邻子边全部重验。任何新增点、事件身份或时钟失败均不计入通过，也不扣除补点额度。
若同一持键指在中点同时侵入本键和下一键，须先确认全部穿入面与擦边面都属于它。下一键及预备指空闲时，才尝试把指腹移回键面中心并略抬预备指，其余 46 轴按两端内插。两边均按原速限和播放器 256 等分重验，有未决或错漏触即拒绝。
失败、缺样或未完成复验的区间切断连续段；只有含完整机械音的非静止连续段才可作研究预览。
改指发布段密验时，若两手材料独立且包围盒严格分离，每个并行任务只复用上次顶点逐位相同那只手的自交结果。材料共用、贴边或有未决时回查整手；每次都重测琴键和指腹。
零个片段也是有效的失败回执，不得补旧轨或把有限采样当作连续碰撞证明。

旧检查点恢复摘要不等于自动续算；acceptedUpdate 只是数值候选资格。原约束行残差不是完整原生表面穿透测量；
完整表面、候选资格及真实原生写出须独立核验。保留真实最后接受步及已记录试探，不将缺失记录解释为零或通过。

## 研究动作预览

source-export 只连接原时间格中相邻且有效的真实候选，保留断格、孤点、取消及未算范围。
`motion-N.json` 采用紧凑 JSON，单个文件不超过 64 MiB；来源哈希对应报告字节，而非检查点。

同曲多段按起止时间、内容摘要排序，在版本目录名中用等宽序号排在摘要之前，避免每次重生成后默认片段随哈希变化。
将实际候选保存到副本 `Resources/Music/<曲目>/motions/<版本>/motion.json`，
运行 `python3 Tools/PerformanceExport/register_research_motion.py <motion路径>`。
核对 bundle 确实含该候选及逐字身份；定向运行 `RecitalStageHandoffTests.stageSurvivesSongAndMotionBindingAndWindowHandoff()`，
确认实际进入候选，再通过 Roamer 验证播放、暂停、seek、切换与关闭。

首／中／尾加载验证不能代替几何中点或 GPU 观察。Debug 研究候选必须明确实际范围及接触残差，不能提升为正式完整动作。

## 原生测量反馈改指

只用于 Debug `localResearch`、`generate`、默认开窗。先对照同谱原版；没有发布段且已测到明确的手部冲突时，才从原计划重选自动指号。保留手别、原谱指法、键钟与踏板；快速复奏不拆组。若目标不唯一或接触证据不足，不生成替代动作。改指搜索无解或耗尽转移次数时保留原检查结果；重建基线失败、总耗时超限或取消仍中止本轮。

1. 指向独立的档案根目录。缺档时，按 `pending-<摘要>.json` 的规划配置，用同版 `PerformanceExport --source-candidate` 配合 `--planning-configuration` 生成候选，再用 `--recital-plan` 重建演奏文件；在 `<摘要>/Study.app/Contents/Resources` 单曲安装 Debug 音乐包。不改原曲库。复跑可能请求另一组。
2. 对照原窗报告和 `focused-<摘要>` 下两份扩窗报告，核对改指事件、`verified-splice.json` 与 `dense-gaps.json`。既有通过点和边不得回退；以真实播放器轨迹检查接缝及发布段各边的 256 等分。有拒绝或缺测时不得拿另一计划的动作填补。
3. 冷载交接只在新副本内进行：用匹配的计划、演奏清单和新动作替换研究曲目，其余曲目不动。显式选 `stage-rain-research.json`，按上节检查注册及错配拒绝；静态预览不装载原生动作。密采样通过不等于连续无碰或整曲通过。

保存命令、退出码、源码及输入身份、xcresult、报告与失败证据至对应 Feature 的 research/，不追加到长期测试指南。

## 独立观察按键

按[离线指腹测量](../../docs/testing.md#离线指腹测量)选择同版已注册动作，仅在测试进程启用 `HP_TOUCH_STRIKES=1`。
在新结果容器中以本次日志 `STRIKE_OUTPUT` 识别另存的 `-strikes.json`；关闭开关不新写或删除旁车，原触点文件不变。
该旁车不注册到 App。
探针用实际回放的离散蒙皮、同一原始材料点及有限键面的零／满行程，独立观察下降和回弹，不输入谱面驱动的键深。
指节过渡按实际解剖父骨计算，不把原生写入骨的补偿转角计成指速。
同一指、多顶点的片段不是音符或重击计数；报告不证明持续接触、峰速或完整演奏通过。
