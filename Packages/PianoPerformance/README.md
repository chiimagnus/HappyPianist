# PianoPerformance

本包提供两个单向依赖的独立库：`ScorePerformance` 和 `PianoPerformance`。
`ScorePerformance` 依赖仅为 MusicCore 和 Foundation。
它拥有唯一的演奏归档值：逻辑音符、物理击键及持有者、来源身份、已选顺序、
控制器、注释、解释来源，以及需要随计划保存的规划配置、指法来源和机械 gate。

`PianoPerformance` 消费 ScorePerformance 的值，拥有指法、联合手别、机械时序、人体运动学、
键面接触、连续路径及腕部轨迹求解；数值依赖 Accelerate、simd 与内部 C target `CPianoContactQP` 仅属于引擎。
公开规划入口 `PianoPerformancePlanPreparation.prepare` 接受中立计划及明确的几何和规划配置；
原生模型提取、资产验证、文件解释、时钟及播放仍由实际消费者持有。两个库均不转发或重新导出依赖。

## 公开值与一致性合同

普通消费者可直接解码并检查已有计划：

```swift
import Foundation
import ScorePerformance

let plan = try JSONDecoder().decode(ScorePerformancePlan.self, from: planData)
let issues = plan.physicalKeyValidationIssues
```

需要直接构造音高、手别、来源音符或 occurrence 身份时，显式 `import MusicCore`；
ScorePerformance 不复制或重新导出这些通用音乐事实。

`ScorePerformanceOrderSelection` 表达已经选定的 requested/applied 顺序及 approximationReason。
来源格式的结构遍历仍由对应 SDK 完成，上层显式映射结果；
这里没有 MusicXML 类型、XML 解析、产品选谱或 profile 选择。

物理 schema 3、`ScorePhysicalKeyPlan.r1PhysicalOwnershipID` 所标识的 v6，
以及 `PianoPerformancePlanningConfiguration.currentAlgorithmID` 所标识的 planning v2
保留原有编码、数值、接受域和错误顺序。
`sourceHandAssignment` 保留生成时解析出的来源偏好，最终规划手别可以独立调整 heuristic 结果。
原始逻辑音符、明确手别和指法不因保存规划结果而被改写。

`r1-retained-hand-fingering-v1` 仅用于本地 DEBUG 研究归档。
`retainedHandPlans` 只对指定的推断手别与手指生成候选，整条快速复奏链共同保留或变更。
回读通过同一 `prepare` 从原谱、实琴几何字节与摘要锁定的基线重演；
不复用准备结果或已经换版的舞台。默认 v2、所有域外击键和音序不变。
这是离散规划，不代表触键或动作通过。

`PianoMechanicalTiming`、`PianoMechanicalGate`、`PianoFingeringMotionLimits`
和 `PianoFingeringSearchOptions` 是独立值；
通用参数构造能力与 planning v2 归档配置的接受域分别保留。
解码不会重新调用初始化器来整理探索顺序、截断跨度或修补输入。

`physicalKeyValidationIssues` 检查已存值之间的既有一致性。
来源文件、实际键盘、配置 SHA、重新准备结果及 gate 与真实调度的整链认证仍归归档消费者。
规划、物理时值生成、rearm/fermata 策略和活跃播放时钟不属于值校验。

## 时间与调度

`ScoreTempoMap` 持有中立速度事件及其时间换算；来源格式的声明选择仍由上层适配。
`ScorePerformanceTimeline` 从唯一计划生成有序事件，`ScorePerformanceTimeSchedule` 统一解析秒数、谱面锚点和通道事件，
`PianoKeyContactTimeline` 消费同一调度及来源身份，不另算接触时间。
按 tick 查询已调度事件或锚点；任意边界查询同时适用于无事件的休止、范围外及尾部时间。
不依赖练习步骤、具体格式、音频设备或活跃时钟；SMF 编码由实际音频适配者负责。

## 验证与后续迁移

```sh
swift test --package-path Packages/PianoPerformance
make check:dependencies
python3 Tools/Build/test-check-spm-dependencies.py
```

独立测试验证归档值、无效物理计划、来源手别、机械参数和规划合同，以及指法、运动学、接触与数值求解。
ScorePreparation 只消费 ScorePerformance 的中立事实；原生归档与离线工具在实际装配点显式接续 PianoPerformance。业务和真实资产夹具的集成测试留在消费者端。

离线工具直接投影专业引擎的选定手别、指法、机械 gate 与物理 release；不再维护旧改写入口。Library/静态准备和求解器的依赖分离由 P2-T4 负责。
长期职责与完整独立能力判据见[架构](../../docs/architecture.md#target-package-boundaries)
和[测试](../../docs/testing.md#independent-capability-acceptance)。
