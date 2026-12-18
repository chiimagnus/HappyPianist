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

物理 schema 3 和所有权 v6 不变。默认指法规划 `r1-bimanual-fingering-v3` 只调整候选排序：
- 快速同键复奏参考前一次实际放键结束到下一次触键准备的余量，轮指是偏好，不是硬约束。慢速复奏、仍持键、其他手指被占用不因此强制换指。
- 若前次已完全松键，同指可在同一时刻开始同键下一击；异键同指迁移必须有正时间。原生生成与指法共用此边界，保留两次击键身份，仍各自验按下、持键和松键。
- 原 MusicXML 声部中，没有其他键同刻起音的近邻单音，跨谱表时可参考前音实际用手。和弦、共用键和身份不明的声部不据此推断。影响选择的声部连接计入计划身份；明确手别、明示指法、音符和机械时钟均不改写。

本地 DEBUG 的 `retainedHandPlans` 只探索指定的推断手别与指法，快速复奏链必须完整纳入范围，域外不变。旧 `r1-bimanual-fingering-v2` / `r1-retained-hand-fingering-v1` 归档仍用同一搜索入口按存档规则重算验证；新研究归档用 `r1-retained-hand-fingering-v2`。各归档仍绑定原谱、键盘与基线摘要。这是离散规划，不代表动作或真实触键通过。

`PianoMechanicalTiming`、`PianoMechanicalGate`、`PianoFingeringMotionLimits`
和 `PianoFingeringSearchOptions` 是独立值；归档解码不会整理探索顺序、截断跨度或修补输入。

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

指法 v3 验收：同键 83 毫秒复奏可轮指，70 毫秒且其余手指仍持键时保留同指；实际 MusicXML 验证了原声部 `01` 与 `1` 分开、缩短重击准备不拆和弦。离线导出中 K.2（176）、BWV 846（549）、布格缪勒 Op.100 No.2（480）和《第一号吉姆诺佩迪》（455）的指号、手别、键号、力度与时钟逐值不变；这四首没有符合本轮窄定义的快复奏。K.2 的 MusicXML/MXL 事实一致，现有 11 份研究归档及 12 条动作经原生加载器冷读通过。未验证新指法的人体可演奏性或动作。

离线工具直接投影专业引擎的选定手别、指法、机械 gate 与物理 release；不再维护旧改写入口。Library/静态准备和求解器的依赖分离由 P2-T4 负责。
长期职责与完整独立能力判据见[架构](../../docs/architecture.md#target-package-boundaries)
和[测试](../../docs/testing.md#independent-capability-acceptance)。
