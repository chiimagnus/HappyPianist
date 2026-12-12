# P2 · 分离音乐基础、演奏事实与专业演奏引擎

阶段结果：静态记谱、曲谱读写、实际演奏事实、指法及物理求解能够分别使用；欣赏和离线生成直接消费专业能力，不再依赖旧 Practice 模块。

## 方案与依据

按 [长期目标](../../../docs/architecture.md#target-package-boundaries) 实现四个独立音乐基础包。保留 MusicXML 的原始格式模型、MusicCore 的格式中立事实、PianoNotation 的几何与绘制，不复制全套语义模型。
新增独立 `Packages/PianoPerformance`，在同一 SwiftPM 包内先采用两个单向 target：`ScorePerformance` 持有唯一计划、已选规划事实、机械时序及格式无关的演奏事件调度；`PianoPerformance` 消费这些值及实际几何，持有离散与连续规划、运动学和接触约束。`CPianoContactQP` 随唯一求解消费者迁入该包，不被纯事实 target 或产品直接导入。两 target 可独立被消费者导入；不为概念层级额外创建多个 SPM。
在 HappyPianistCore 内设置 `ScorePreparation` target，组合现有格式解析、钢琴选谱、书写投影、音乐解释和计划构建。Library 按真实业务消费它；Shared/Recital 与 PerformanceExport 直接消费准备结果、演奏事实与独立引擎，不能通过 Practice 取共用能力。实际文件名与必要访问级别按 P1 的调用者核查，不公开内部实现、不保留转发模块或 @_exported。

<a id="p2-t1"></a>
### P2-T1 · 彻底解除 MusicXML 与 MusicCore 的格式耦合

现行 `Packages/MusicXML/Package.swift` 的正式与测试 target 依赖 MusicCore；`MusicXMLModels.swift`、`MusicXMLParserDelegate*`、`MusicXMLWritten*`、`MusicXMLStructureExpander` 等公共模型、解析器及结构操作直接使用共同类型。原 [P0 独立性补充审查](../piano-notation-engine/audit-p0-package-independence.md) 已确定整改边界，本任务是唯一实施 owner，不重新打开原 P0 审计。

先在同一任务中分类公开字段、原始文档身份、时基/精度、声明与作用域；MusicXML 拥有 XML/MXL 专有事实、格式验证与必要文档结构操作，MusicCore 保持中立语义。对现有 `ScoreWrittenPitch`、`ScoreWrittenRhythm`、`ScoreTimebase`、记号、editorial、重复/结构等共享类型逐项划界，在现有上层适配路径（最终归 ScorePreparation）转换；独立格式不能因固定通用时基或产品假设丢失原值。通用规则只保留一个语义实现；有必要的格式表示与中立表示是不同事实，不维护双向可写镜像。先在同任务验证新 API 与全部调用方，再删除过渡 API、import、manifest 边与已不需要的测试依赖。
P1 已实现的源属性、演奏行为、书写墨迹与身份保留，不能以完成全 MusicXML 规范或新增记谱语义作为本任务前提；不要覆盖尚未实现的第 83 批。

验收：MusicXML 在隔离目录不携带其他音乐包独立构建/测试，最小外部 Swift 消费者读 XML/MXL 并访问格式事实，无公开 MusicCore 类型；MusicCore、MIDIFile、MIDIIO、PianoNotation 独立性保持。逐项复验原始精度、Unicode、异常/损坏/大压缩输入、partwise/timewise、合法非钢琴结构、反复、谱表与全部已支持规则；五曲冻结语义/物理事件/记谱与现有视觉证据不退化。用现行依赖脚本删除 MusicXML → MusicCore 例外并增加真正会失败的负例。

<a id="p2-t2"></a>
### P2-T2 · 建立唯一中立演奏计划与调度

`ScorePerformancePlan.swift` 的 order 当前是 MusicXMLOrderSelection，`ScorePhysicalKeyPlan.swift` 依赖解释 profile ID 与规划记录，`PianoPerformancePlanPreparation.swift` 把 Gate、FingeringPlanner 嵌套参数与结果直接存入 plan；`AutoplayPerformanceTimeline` 混合音频事件与 advanceStep/advanceGuide，`PianoKeyContactTimeline` 接收 PracticeStep/Guide。仅移动这些文件会造成反向依赖。

将格式中立的 `ScorePerformancePlan`、物理 stroke/owner、音乐解释结果、机械事件/gate、规划配置/结果中需要随归档保存的值与时间换算、事件排序/区间状态及序列构造归 ScorePerformance；已有通用事实继续归 MusicCore。拆出实际可持久化参数和值的唯一类型所有者，让引擎消费它们而不是让计划依赖求解器嵌套类型。格式特有 order/profile 的语义在现有上层适配入口映射到中立值（T4 再迁入 ScorePreparation）；保持现行编码字段、ID、SHA、数值与失败口径，不复制同义模型或另起时基。
把 `MusicXMLTempoMap` 的通用演奏时间算法、`AutoplayTimelineTimeSchedule`、`PerformanceRangeStateResolver`、`PracticeSequencerSequenceBuilder` 的共用音乐事件部分从练习依赖中提取为唯一事实调度；MIDI 文件编码留实际输出适配入口，消费 ScorePerformance 和 MIDIFile，不让中立事实依赖具体文件格式。`PianoKeyContactTimeline` 中可独立表达的已调度接触事实与练习 guide/step 映射分开；保留演奏、谱面或求解确有需要的时间范围及手别，高亮为呈现投影，删除仅服务旧业务的 steps/guides。按现有调用链分离诊断事件映射，不让纯事实 target 依赖持久化诊断。保留既有排序、重复同音 rearm、踏板恢复、pause/fermata、tempo ramp、range start、取消以及 source ID。不要将不同用户会话的独立实际时钟强行合并。

验收：现有 MusicXML → 准备 → plan → MIDI/音频事件、谱面高亮、物理键门及离线归档字节或规范化逐字段等价（不可避免的可重建差异明确解释并重建同版资产，不改 SHA 冒充旧结果）；全部适用手别、范围、速度、循环、复奏、延音、跨声部、异常时基与播放边界。中立调度可直接从真实计划生成音乐与机械事件而无需 Practice step/guide；Shared/Recital 与 PerformanceExport 的完整准备入口在 T4 同步收敛。无硬件的最小 ScorePerformance 消费者独立使用，不链接接触 QP、RealityKit 或宿主。

<a id="p2-t3"></a>
### P2-T3 · 将指法、人体运动与接触求解收敛为专业引擎

迁移 `PianoFingeringPlanner`、`PianoJointFingeringPlanner`、`PianoFingeringKeyboardLayout`（及真实几何适配）、`PianoMechanicalContactTimeline` 的机械规划、`PianoPerformancePlanPreparation` 的规划行为、`PianoHandKinematics`、`PianoHandContactSolver`、`PianoCMCCorrectiveField`、`PianoContactGeometry`、`PianoSurfaceContactReview`、`PianoSkinSurfaceReview`、`PianoHandSurfaceConstraints`、`PianoWristTrajectory` 及 `PianoContactQP`/C target。用已经确定的 ScorePerformance 值输入输出解开 guide/step 与格式依赖，显式传真实键面、手型参数、已选时序和必要取消预算；不以角色名或曲名选择算法。
移动相关独立测试、C 依赖、头文件和许可、实际工具与研究调用方；逐项检查 `PracticeTests` 和 Native Host 的 @testable 接入，独立引擎不依赖库、UI、ARKit/RealityKit、模型服务或 Practice；Accelerate/simd 等数值能力保留。既有逻辑和容差不变，不在本任务修 T22 的碰撞缺陷或追求新轨迹。将原位无用实现及桥接在实际替代后删除。

验收：独立引擎构建及全部规划/接触/运动学/连续路径测试通过原基线；冻结相同真实谱、键盘、候选/约束、成功和失败状态及数值（对有浮点容差的测试沿用原阈值），相同 QP 条件、取消/预算/不可达不伪造成功。欣赏归档、原生研究调用和 PerformanceExport 实际消费新入口；纯引擎最小外部消费者不启动 App、不加载角色资产。更新同一依赖门禁并以反例验证旧依赖不能重新进入。

<a id="p2-t4"></a>
### P2-T4 · 收敛曲谱准备并退役旧 Practice 模块

真实路径是 `PracticePreparationService.prepare` 读源、解析、钢琴逻辑乐器选择/结构展开、路由、速度/力度/踏板/装饰解释、`ScorePerformancePlanBuilder` 与书写/guide/step 投影。欣赏 `RecitalArchiveLoader` 的 `LoadedRecital.prepared: PreparedPractice`、`prepareExportSource` 与 Library 均消费不同子集。
以该入口拆出唯一 ScorePreparation 业务适配：迁移 `ImportedMusicXMLFile` 的合适所有者、`MusicXMLLogicalInstrument`、分类/选谱、HandRouter、MusicXML*解释器、`ScoreTimingScheduleBuilder`、`ScorePerformancePlanBuilder`、`ScoreNotationProjection`、`Written*Projection` 等现有逻辑。仅在各自职责需要时解析与准备书写、演奏；不提前构造 guide/step 或因无练习步骤拒绝合法的静态乐谱。以 `ScorePreparation` 的真实入口替代 `PracticePreparationService` 和 `PreparedPractice`。仅保留 R1 需要的演奏事实、小节、来源身份与必要的领域错误。
删除 Practice 前，先将其中仅依赖 Foundation 的 `RecitalStageConfiguration` 及现有配置校验测试迁至 HappyPianistCore 的独立 `RecitalAssets` target；同步迁移 Shared、`Tools/PerformanceExport/StageSelection.swift`、Host 配置测试等实际消费者的 import、manifest 和 Xcode product 依赖。该 target 只承载现有不可变资产合同与校验，保持编码字段、文件身份、路径边界和 Debug/Release 研究资产规则，不引入渲染、准备或求解依赖。P3-T1 在此基础上接续原生钢琴、人物和舞台装配，不再承担阻塞旧模块退役的配置抽离。
待全部现有消费者完成迁移，删除不再使用的 step/guide 及整个旧 Practice target、测试 target 名称和项目链接，不留下空 target、兼容转发或 @_exported。
P2-T2/T3 已先分离共同事实与求解能力；本任务迁移格式适配和准备入口，使产品组合依赖方向成立。每个交付单元均可编译，不用临时循环或长期 re-export。Library 只为业务确需的曲谱检查/导入调用准备，不为曲库索引引入动作求解。Shared/Recital 和离线工具改为按需取得共同结果，而不是以空或假练习会话绕开要求。

验收：真实曲库导入/静态看谱/欣赏匹配与离线工具按各自输入接入；相同书写、演奏及来源事实与冻结 baseline 等价，保留原有失败语义、取消、事务及必要领域错误与测量。独立静态记谱不初始化播放器、设备或数值求解；真实准备不生成第二套演奏事实。RecitalAssets 仅依赖 Foundation，独立构建及迁入的配置测试通过；Shared、离线导出与 Host 的现有配置消费者直接接入，原资产编码和校验结果不变。删除 Practice 后双端与实际工具仍可编译，manifest、源码 import 和测试成员中无空壳或转发依赖。

## 阶段验收

逐任务运行受影响独立包及现有 `NotationIntegrationTests`、`PracticeTests`、`LibraryTests`、真实 Host、归档与离线生成测试；核对旧 Practice 模块与无消费者接口彻底退出；全量运行所有现有包（含新两 target）及 dependency check。保留 P1 冻结事实、已存在的缺陷和实际验证条件。五曲书写/演奏/机械时序、源身份、音频序列、规划、动作采样等价；新增包没有隐式导出、双份事实、循环、仅测试能使用的生产接口或未迁移消费者。按 P1 基线与通用验收指南核销适用条件与缺口，阶段审计 Go 后进入 P3。
