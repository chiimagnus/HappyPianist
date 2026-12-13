# PianoPerformance

当前包提供独立的 `ScorePerformance` 库，依赖仅为 MusicCore 和 Foundation。
它拥有唯一的演奏归档值：逻辑音符、物理击键及持有者、来源身份、已选顺序、
控制器、注释、解释来源，以及需要随计划保存的规划配置、指法来源和机械 gate。

专业规划引擎尚在 HappyPianistCore 的 Practice target；
其迁移由[架构计划 P2-T3](../../.github/features/architecture-refactoring/plan-p2.md#p2-t3)负责。
当前没有空的 PianoPerformance 引擎 target，也没有旧类型的转发或重新导出。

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

独立测试通过普通公开 import 验证归档值、无效物理计划、来源手别、机械参数和规划合同。
实际 Practice、原生归档与离线工具同时消费这里的唯一定义。

专业指法与动作求解、Library/静态准备和求解器的依赖分离仍由 P2-T3/T4 负责。
长期职责与完整独立能力判据见[架构](../../docs/architecture.md#target-package-boundaries)
和[测试](../../docs/testing.md#independent-capability-acceptance)。
