# P0｜收敛音乐领域职责，拆分可独立复用的 Swift Packages

优先完成架构整理，再推进 P1–P4。将通用音乐事实、MusicXML、MIDI 文件处理和钢琴记谱拆为独立可复用的 Swift Packages，与练习业务及实时设备解耦；保持当前所有可用功能、同版演奏归档和测试证据，不在本阶段新增 MIDI 导入或记谱规则。

> 本页保留已执行的 P0 方案及验收契约。后续确认的[长期目标架构](../../../docs/architecture.md#target-architecture)要求 MusicXML 与 MusicCore 相互独立，当前允许的 MusicXML → MusicCore 边仅是迁移前的过渡状态。整改依据及验收条件见 [P0 补充审查](audit-p0-package-independence.md)；本页原有任务的完成状态不因此改变，具体整改由[独立架构计划 P2-T1](../architecture-refactoring/plan-p2.md#p2-t1)负责；执行以现行类型化 SDK 职责与能力保全契约为准，不能把旧“上层适配”解释成将格式语义迁入产品。本页原方案、原 Go 与任务状态作为历史保留。原模拟器/宿主门禁仅记录已结束的 P0；后续 P1–P4 按 [现行记谱引擎验收](../../../docs/testing.md#notation-engine-acceptance)，不重复 P0 或启动 Simulator。

## 方案与依据

基线 dc904b05，现有 `Packages/HappyPianistCore/Package.swift` 中 Notation 依赖 MusicXML 和 Practice；Practice 又依赖 MIDI、Diagnostics、CPianoContactQP。Notation 的实际输入包含 `ScoreNotationProjection`、`MusicXMLMeasureSpan`、`PracticeHandMode` 等。Bravura 由 AVP 的 Info.plist 和 Bundle.main 注册，视觉测试也依赖 App 宿主。独立看谱因此不能独立于练习、实时 MIDI 或接触求解器使用。

MusicXML target 除了 MXL/XML parser，还有通用音高、节拍、谱表、手别、tempo/控制器等音乐事实，以及 MusicXML 特有的演奏解释；`ScoreNotationProjection` 和 `ScorePerformancePlan` 位于 Practice。现有 MIDI target 的 14 个源码文件主要处理实时设备：CoreMIDI input/output、endpoint、MIDI 1/2 事件、timestamp、流分发、刷新及输出诊断。它不是 SMF 文件解析器；`PracticeSequencerSequenceBuilder` 在 Practice 中实现运行时事件投影与 SMF 编码，Take 的导出也调用该实现。

MusicXML 现有 43 个源码文件，直接 import Foundation、UniformTypeIdentifiers、ZIPFoundation，manifest 不依赖 Practice；这是最适合优先独立的格式库。但 `MusicXMLPracticePartSelector`、`MusicXMLPianoGrandStaffNormalizer`、`MusicXMLHandRouter` 及演奏解释仍须按职责归属，独立解析器不能默认筛掉非钢琴乐器或推断用户手别。

### 目标 Package 边界（名称暂定）

| 独立 Package | 职责与依赖方向 | 本阶段交付 |
| --- | --- | --- |
| `MusicCore` | 已有且确需共享的格式中立音乐事实：音高、节奏、谱表、声部、小节、事件/身份与书写—演奏映射；不依赖格式、UI 或产品业务 | P0-T2 |
| `MusicXML` | MusicXML/MXL 文件解析、格式验证、源文档信息；依赖必要的共同音乐模型和压缩库，不依赖 MIDI、Notation 或钢琴练习。写入能力按 P4 补齐 | P0-T5 |
| `MIDIFile` | SMF 文件读写与原始轨道、通道、时间基、事件和元数据；不依赖实时 CoreMIDI、UI 或产品诊断；格式原始事件不强制经过记谱模型 | P0-T3 抽离现有编码；P3 新增读取，P4 补齐导出 |
| `PianoNotation` | 消费格式中立谱面及可选播放 overlay；专注钢琴排版、字体、原生渲染与视觉导出，不依赖 MusicXML/MIDIFile、Practice 或接触求解 | P0-T4 |
| `HappyPianistCore` | 组合以上能力，持有曲库事务、练习评价、实际 transport、实时设备通信及钢琴物理演奏事实 | 迁移真实消费者 |

`MusicCore` 不是新的全能框架：先复用必要的共同值类型与身份，不迁移全部 `ScorePerformancePlan`、物理击键表或 App 状态。格式层保留各自的原始语义与来源，公共音乐事实只维护一份；不把文件语法、原始事件、书写谱面和实际演奏误作同一种数据，也不维护两份可写的同义模型。依赖单向，无循环；调用者可只导入所需 package，并接受其最少必要依赖。

其他可独立复用候选：

- `MusicTranscription`：MIDI 记谱推断属于文件读取之后、排版之前，不归入原始 MIDI 解析器或绘制引擎；P3-T1 根据真实实现、依赖与独立消费者确定 target 或独立 package，P0 不创建空壳。
- `MIDIIO`：现有实时 MIDI 1/2 输入、输出与设备生命周期有独立工具库价值；P0-T6 先清除不必要的产品依赖并核对原生 API、通用诊断边界和独立设备测试，只有能够真实独立使用且不增加重复机制时再拆独立 package，否则保留清晰的现有 target。
- `PianoPerformance`：手别/指法/连续运动/物理接触算法有研究复用价值，但仍在 R1 演进；本 Feature 只解开记谱对其依赖，不将拆分全部 R1 算法作为 P0 阻塞项。成熟后由 R1 的实际契约决定。

四个明确 package 先留在本仓库 `Packages/`，分别拥有 manifest、最小公开 API、可独立运行的测试、适用资源及必要使用说明。公开给其他开发者使用是未来目标，不是本次外部发布授权；不创建远端仓库、打 tag、发布 SDK 或修改许可证。正式公开前另行核对仓库和各组件许可证、字体/依赖/测试曲谱许可及实际支持平台。Package 名称、内部最少必要 targets 和具体类型归属由 P0-T1 的真实依赖证据确定。

<a id="responsibility-boundaries"></a>
### 单一职责与依赖验收

允许的方向是 MusicXML → MusicCore，PianoNotation → MusicCore，后续记谱推断 → MIDIFile + MusicCore，产品 → 所需通用包。
MIDIFile 的 SMF 原始事件不必依赖 MusicCore；仅共享确实相同的基础值类型。
MIDIIO 的平台通信不得依赖文件读写或记谱。包之间不循环依赖，不通过传递 import、全量 umbrella product、重新导出产品类型或测试辅助包变相耦合。

| 职责 | 唯一所有者 | 不应承担 |
| --- | --- | --- |
| 音乐语义和稳定身份 | MusicCore：必要的共同值类型、书写事实及 occurrence 关联 | 解析 XML/SMF、设备、用户存储、物理求解 |
| MusicXML 文档 | MusicXML：`MusicXMLParser`、MXL 容器、格式字段、文件校验和后续 writer | 自动选钢琴、决定实际手别/指法、练习语义 |
| 标准 MIDI 文件 | MIDIFile：SMF 事件、轨道、通道、时基和编解码 | 音乐量化、重分轨、设备连接、播放时钟 |
| 实时 MIDI I/O | 现有 MIDI target 或独立 MIDIIO：CoreMIDI 端口、消息、设备与平台时间戳 | 文件解析、播放业务、产品诊断持久化 |
| 记谱几何 | PianoNotation：从书写事实与布局约束计算谱面几何 | 猜测音符时值、决定演奏顺序、改变音符 |
| 渲染与呈现 | PianoNotation：根据同一几何输出原生绘制、滚动/分页与后续图形导出 | 重新排版另一套谱面、掌管播放或曲库状态 |
| 产品装配与运行 | HappyPianistCore/AVP：曲目选择、事务、解释与实际演奏计划、transport、练习、接触与空间呈现 | 重新实现通用解析器、文件编码、记谱排版 |

领域事实仅有一个可写所有者。原始文件事实、规范化书写事实、实际演奏事实和显示几何有不同语义，可以通过稳定身份映射及只读派生连接，不能因去重而丢失原始数据，也不能建立两套可变同义模型。
例如 `PracticeHandMode` 的设置/持久化仍属于 Practice，记谱只接收当前显示选择；
`ScoreNotationProjection.Overlay` 当前引用 `ScorePerformanceNoteEventID`，须沿真实消费者分离中立的 occurrence 关联与产品运行事件，不能为了高亮而导入全部 Practice。
`MusicXMLPracticeContracts.swift` 同时包含 ScoreHand/Assignment、PracticeMeasureID 与 ScorePerformanceTempoEvent，按实际语义和调用者迁移，不整文件机械归入 MusicCore。

每个迁移任务必须在该任务内同时改正式消费者、测试、manifest/资源与实际文档 owner，并删除替代完成的旧定义、兼容桥、冗余配置及无用代码；不把所有接入拖到 P0-T4。
按仓库原生优先、actor 隔离、唯一状态所有者、原子提交与最大可行验证要求执行。
不以新协议/工厂/状态机、万能 Core、额外 SDK 或 Package 数量充当模块化成果；新增边界必须有实际独立用途、明确输入输出、可测结果及依赖收益。

## 任务

<a id="p0-t1"></a>
### P0-T1 核对实际依赖与冻结行为基线

- **位置**：`Packages/HappyPianistCore/Package.swift`、Sources/{MusicXML,MIDI,Practice,Notation,Library}、`HappyPianist.xcodeproj/project.pbxproj`、`HappyPianistRoamerTests.xcodeproj/project.pbxproj`、`Tools/PerformanceExport/Package.swift` 及所有相关测试/资源。
- 以 CodeGraph 的符号和调用路径、实际 manifest/import、Xcode package product references、测试和 Git History 为依据，逐项确认共同音乐模型、格式适配、记谱、实时设备、SMF 序列化、演奏解释及练习/物理规划的所有权。列明四个独立 package 及实时 I/O 的文件迁移清单、直接/传递依赖、公开 API、状态所有者和真实消费者，资源/许可、格式专属与产品专属类型和必须保留的不变量；区分 MusicXML 原始文档、共同音乐模型与产品演奏计划。对照上表逐项确定迁移/保留/合并/删除；追踪构建、资源、测试 fixture、离线工具及 R1 所有相关调用者。只为已有耦合和实际独立用途选择边界，不提前锁定不必要的 targets。
- 冻结同版五首曲目、NotationFidelity fixture 的源事实/几何/图像 golden、现有 plan/physical key/tempo/CC、R1 归档及 Take MIDI 导出，记录版本和环境。现有失败与本次重构回归分开，不改 golden 掩盖已有缺陷；P1 外部规范与视觉基准可复用本阶段证据。
- **验证**：依赖图能解释真实入口至输出；确定可执行的最小 package/target 边界与迁移顺序；按阶段验收入口取得重构前结果。若某项依赖需要确认，用最小编译/迁移实验判断，保留失败及选择依据，不提前制造完整平行引擎。先核对 SwiftPM/Xcode 实际 graph、SDK 和现有构建参数，证明本地 package 依赖可解析且同一依赖身份不被重复链接；不修改 deployment target 或引入远端发布流程。

P0-T1 的实际文件归属、迁移边界与重构前验收记录见 [baseline.md](baseline.md)。该记录为冻结证据，不是已迁移架构声明。

<a id="p0-t2"></a>
### P0-T2 解除书写记谱对 MusicXML 与练习业务的耦合

- **位置**：`MusicXMLModels.swift`、`MusicXMLWrittenPitch.swift`、`MusicXMLPracticeContracts.swift`、`MusicXMLSourceIdentity.swift`、`MusicXMLPerformedOrder.swift`、`MusicXMLMeter.swift`、`MusicXMLTempoMap.swift`、`ScoreTimingSchedule.swift`、`Practice/ScoreNotationProjection.swift`、`Practice/ScorePerformancePlan.swift`、Notation 的 model/layout/presentation 入口及实际消费者。
- 依据 P0-T1 落地独立 MusicCore package，分离共同音乐事实与 MusicXML 专有语法、演奏解释；复用并迁移现有值类型/身份，不再创建并长期同步另一套领域模型。MusicCore 不依赖任何上层格式、记谱、Practice、设备或宿主。建立格式中立的记谱输入，包含书写音符、谱表/声部、小节、记号、可用源身份及实际 occurrence 关联；静态谱面允许无 playback overlay、无需 `PreparedPractice` 或生成虚假演奏事件。中立值类型不携带产品持久化 schema、设备资源、UI 状态或解析器。演奏计划仍为播放/琴键/动作事实源。通用显示高亮、手别过滤与滚动位置从实际 host 以只读值/必要事件映射传入；保留 `PracticeHandMode` 设置、`PreparedPracticeScoreContext` 产品语义与 `ScorePerformancePlan` 的实际运行所有权，不要求独立记谱端知道 Practice session 或物理击键表。
- 保持 MusicXML 原始 source ID、顺序、语义、revision、精度与现有映射；必要变更用可检验迁移与序列化合同证明相等。不为更名重写每个 MusicXML 专有类型或求解器。所有迁移的旧定义、无消费者的类型桥和重复转换随本任务删除。
- **验证**：书写/演奏事实、有效 scope、连线/重复 occurrence 与现有数值 golden 等价；原有 MusicXML 导入、准备、播放、高亮、范围/分手、指法、练习进度及 R1 同版归档保持正确。新记谱输入的独立构造不依赖练习会话或物理求解；测试无演奏计划的静态谱面、有 occurrence 的重复演奏与相同书写事实不同显示状态。MusicCore 独立使用者可构造/比较必要音乐事实，依赖图无上层包。

<a id="p0-t5"></a>
### P0-T5 拆出可独立使用的 MusicXML Swift Package

- **位置**：现有 `Sources/MusicXML/` 的 `Parser/MusicXMLParser.swift`、parser delegates、`MXLReader.swift`、`MusicXMLImportSafety.swift`、`MusicXMLTimewiseConverter.swift`、`MusicXMLModels.swift`、`MusicXMLPracticePartSelector`、`MusicXMLPianoGrandStaffNormalizer`、`MusicXMLHandRouter` 与现有 MusicXMLTests；P0-T2 新模型、实际 Package.swift、Library/Practice/离线导出消费者。
- 抽离为可由其他 Swift 工程单独依赖的 MusicXML package：原始 bytes/URL/MXL 解析、真实文档验证及书写语义输出；保留既有源标识、元数据、多 part/staff/voice 和已解析的格式专属信息；对当前无法完整解析的内容保留原始输入并明确支持边界，P1 再补齐，不能在 P0 宣称已无损解析全部 MusicXML。现有 MXL 安全边界、编码识别、取消、typed error 保持。通用结构展开按真实格式语义归属；`MusicXMLPracticePartSelector` 的产品选择、`MusicXMLPianoGrandStaffNormalizer` 的钢琴归并、`MusicXMLHandRouter` 的手别建议和产品演奏解释在上层按需调用，独立 parser 不执行这些产品策略。原始文档解析与钢琴适用性验证是两个操作；非钢琴合法结构不能因曲库筛选规则被解析器拒绝。当前解析器未支持的合法格式特性按既有支持范围处理，不为 P0 扩展整个 MusicXML 标准。复用 MusicCore，避免复制共同事实。
- 迁移全部现有调用者与测试，清除旧格式 target/重复实现。公开 API、最小使用示例、支持范围与不支持项按实际能力记录；不把已有钢琴子集冒称完整 MusicXML 标准。P1 完善钢琴适用语义，P4 完成 writer；本阶段不提前实现 writer、不发布外部版本。核对第三方 ZIP 库和夹具许可，公开示例只使用许可明确或原创数据。
- **验证**：独立使用者只依赖 MusicXML（及声明的必要依赖）可解析真实 partwise/timewise/MXL 文件并读取完整已支持的谱面事实，不链接 HappyPianistCore、PianoNotation、MIDIFile 或设备模块；多乐器/多 part 样本不被产品策略过滤。既有 MusicXMLTests、Host parser/structure/hand routing、曲库导入与准备、R1 源身份及离线工具均按 P0 基线复验。清点实际独立 package 依赖和资源，不以新目录存在作为完成。

<a id="p0-t3"></a>
### P0-T3 抽离独立 MIDIFile 文件编码

- **位置**：`Practice/Runtime/Playback/PracticeSequencerSequenceBuilder.swift` 的 `buildSequence` / `resolvedOutput` / `midiChannelMessage` / `eventPriority`、`PlaybackSequenceBuilder`、`Practice/Runtime/Recording/RecordingTakeStorage.swift` 的 `RecordingTakeSequenceAdapter`、`MIDIFileDocument` 及相应测试。现有 buildSequence 使用 AudioToolbox、固定 60 BPM、`MusicXMLTempoMap.ticksPerQuarter` 及秒时间戳，文件编码与产品播放解释混在一起。
- 在调用者保留输出能力选择、演奏事件排序策略、秒→目标时基映射及降级原因；将平台 SMF 序列化抽为独立 MIDIFile package，编码接口只接收明确时基、已确定事件/时间和所需轨道信息，不接受 Practice plan、MusicXML 类型、设备端点或产品诊断。当前默认值及播放行为保持不变，由旧消费者按其真实约定显式传入；核对 Apple SDK 与实际输出后选择最小必要原生编码。无需为尚未实现的 reader 建立空 target 或抽象。
- P3 的 SMF reader 和 P4 的完整音乐交换 writer 沿同一 package 接入，避免重复实现格式编解码；当前基于秒的 60 BPM 播放序列不是保留原始音乐节拍/轨道的曲谱导出。将现有 Take 和参考播放的实际文件写入迁移到新 API，同任务删除旧编码实现。
- **验证**：独立调用者不引入 MusicXML、Practice、CoreMIDI 或 AVP 可编码实际样本并由独立 SMF 解析验证；对重构前后 note-on/off、同时间事件顺序、controller、时基、速度、持续时间、输出近似、非法值和超限输入做语义对照。复跑 `PracticeSequencerSequenceBuilderTests`、参考播放与 Take 导出测试及实际打开/播放结果，保持现有输出合同。

<a id="p0-t6"></a>
### P0-T6 收敛实时 MIDI 设备通信与产品诊断职责

本节保留已完成阶段的历史方案。2026-12-12 独立应用诊断模块及实时设备业务已经退役，MIDIIO 仅作为独立包保留，不再接入当前 App；后续不得为兑现历史方案恢复已退役的诊断 owner。

- **位置**：`Sources/MIDI/CoreMIDIInputEventSourceService.swift`、`CoreMIDIOutputService.swift`、`CoreMIDIUtilities.swift`、`MIDI1InputEvent.swift`、`MIDI2InputEvent.swift`、`MIDIHostTimeConverter.swift`、`PerformanceSourceTimestamp.swift`、`PianoOutputMetrics.swift`、`DiagnosticsReporting+OutputMetrics.swift`，及 `CoreMIDIPracticePlaybackService`、AVP 的 MIDI connection/recording、`LiveAppGraph`、现有 MIDITests。
- 现有输入/输出 service 直接接收 `DiagnosticsReporting`，输出指标也引用产品诊断。把设备生命周期、原生消息、端点、时间戳及通用错误/必要度量与产品记录策略明确分开；通过真实装配点复用现有诊断 owner，保持完整可观察性。不为了独立化新增第二套诊断、重试、设备监听、调度器或重复事件模型。
- 先以实际依赖图和设备测试确认独立 MIDIIO package 的收益与可行性：若脱离产品后仍有完整的设备枚举/连接、MIDI 1/2 输入输出和资源释放 API，则抽为独立包；否则保留清晰的现有 MIDI target，记录具体未能独立的依赖及后续边界。无论采用哪种结构，都不得让实时模块依赖 SMF 文件解析、乐谱或练习业务。迁移所有实际消费者和相关测试，删除无用/错位实现；不得改变真实设备状态或后台行为。
- **验证**：现有 MIDITests、MIDI2ValueMappingTests、CoreMIDIPracticePlaybackServiceStopTests、PracticeMIDIInputCoordinatorTests、RecordingMIDIInputTests 及可用真实设备的输入/输出、连接/断开、切换、并发/取消、时间转换、flush/stop、释放、录音和诊断回归。独立包若成立，最小调用者不依赖产品诊断或宿主，真实设备不可用则单列实际缺口，不以模拟证明实体输出。

<a id="p0-t4"></a>
### P0-T4 落地独立记谱 SPM，迁移全部真实消费者

- **位置**：P0-T1 确定的新 package manifest 与源/测试/资源目录；现有 HappyPianistCore manifest、`GrandStaffNotationView`、`GrandStaffNotationRenderer`、`GrandStaffNotationLayoutService` 及其全部支持文件；Bravura.otf、Info.plist、视觉测试、两套 Xcode project 的实际 package 配置、离线 PerformanceExport manifest/import。
- 在 P0-T2/T5/T3/T6 已分清的边界上移动实际记谱引擎、Bravura 资源及必要测试至独立 PianoNotation Swift Package；只消费 MusicCore 的共同事实与必要显示输入，不把 MusicXML、MIDIFile 或记谱推断再次塞入渲染 package。将排版计算、字形度量、几何输出和 SwiftUI 呈现按现有职责分开；渲染器消费确定几何，不再次推断音乐语义，不控制播放。内部 target 不以每个 service、每种输出格式或文件夹为单位机械拆分。通过实际 SDK 核对包资源加载与字体注册；将同版字体、许可及其度量的唯一资源所有权交给 package，移除依赖 Bundle.main 或重复注册/资源。公开 API 仅覆盖真实消费者及独立看谱入口。
- 迁移欣赏、练习、曲库、App Host Tests、Roamer 测试工程、已有离线工具和构建配置；保持各独立 package 不反向依赖 HappyPianistCore，产品模块按需组合其公开能力；独立包测试不引用宿主或产品测试辅助代码；现有 HappyPianistTestFixtures 中的通用夹具按许可与所有权迁移到其实际需要的包测试资源，跨包整合夹具保留在产品测试层，避免测试依赖倒置或重复维护同一 golden。更新 `docs/architecture.md`、`docs/data-flow.md`、`docs/configuration.md`、`docs/testing.md` 中实际契约；同步 P1–P4 的旧路径锚点至实际落地路径，不改其需求或提前宣告 MIDI 支持。清除旧 target、重复源码、资源、测试和无消费者兼容层，不新建外部发布流程。
- **验证**：独立 package 能在已支持的 visionOS 27.2 测试环境编译，并仅凭真实谱面数据及包内字体渲染五线谱；依赖图证明 PianoNotation 不传递引入 MusicXML、MIDIFile、Practice、CoreMIDI I/O、CPianoContactQP 或 AVP host；只解析 MusicXML 或编码 SMF 的独立使用者也不链接记谱/练习系统。重构前后以相同 fixture、尺寸和字体比较源事实、布局、实际像素、演奏计划和用户流程。实际 App 及 Roamer 测试工程构建、原生欣赏/练习、现有离线 PerformanceExport 入口继续运行，不以独立编译代替真实接入。

## 阶段验收

- **独立消费者与单一职责门槛**：分别以最小独立 Swift 调用者验证 MusicCore、MusicXML、MIDIFile、PianoNotation 的现有公开 API、必要依赖与独立使用结果；若 MIDIIO 已拆包，也执行对应入口。用实际 manifest、resolved graph、编译/link 结果与真实输入输出证明允许依赖方向，没有循环、产品反向依赖、重复模块/字体、隐藏的宿主测试依赖或只靠 umbrella import 才能运行。检查 public API 不泄露产品内部类型；静态看谱无需播放计划、文件编解码无需设备；同一事实和时钟不由两个模块维护。
- **包交付与维护门槛**：各包保留独立 Package.swift、必要测试/资源、最小使用示例、已实现范围及实际平台说明；不提前编写未实现 API 的文档。按实际版本核对依赖/字体/夹具许可证及署名，明确仍需授权的公开发布事项，不复制私有曲谱或创建外部仓库。长期模块边界更新现有 architecture，数据身份与事实归 data-flow，运行命令归 testing/configuration；本 Feature 的计划不是已交付架构说明。每个任务内完成旧代码清理与原子化提交，保留他人的 R1 工作，P0 审计只核验，不替代前序接入。

- P0-T1 的全部适用基线、真实入口、文件/资源迁移、源/演奏身份与同版 R1 归档不变量须复验。覆盖 MusicXML/MXL、UTF-8/16、partwise/timewise、五首真实曲目及极端记谱、所有原有设备/输入输出状态、录音导出、缺失/损坏资源、权限/取消/切曲/seek/退出、尺寸/主题/无障碍，以及可执行的最大组合。
- 使用现有 [测试入口](../../../docs/testing.md) 的 visionOS 27.2 package/App scheme，并在每个独立 package 的实际 scheme 中执行独立单测，PianoNotation 额外执行真实渲染回归；更新已变更的测试命令和路径。先定向回归后全量测试、`make build:simulator SIMULATOR_ID=<核实的UDID>`、`make test:simulator SIMULATOR_ID=<核实的UDID>`，实际 UI 使用 Roamer。现有离线 PerformanceExport 的 macOS 构建仅验证其既有工具契约，不扩大 App 平台承诺。可用真机按既有入口验收，隔离其他 R1 工作的构建与设备。
- 验收通过须证明独立性、语义/输出等价与消费者迁移完整，不能用目录移动、新包编译成功或减少行数代替；所有实际依赖、运行消费者、异常和未测项经阶段审计核销后，才进入 P1。明确列出未测项、原因、影响、替代证据及补验方式。P0 不修 P1 已知记谱缺陷、不改变 R1 动作验收，不提前扩展产品范围；若新边界需要额外工程，以真实依赖和行为验证决定，不引入多余层次。
