# 架构

HappyPianist 的正式运行时是原生 visionOS App；Mac 为开发欣赏入口，共享 Swift 包承载曲谱、演奏及曲库逻辑。

<a id="target-architecture"></a>
## 长期目标架构

HappyPianist 是由独立音乐基础设施、专业引擎和产品业务组合而成的原生应用。
即使移除两个 App、Shared 和 HappyPianistCore，独立音乐基础包与专业引擎仍保有各自已经支持的能力，可按其声明的依赖独立使用、测试、演进和公开发布。
以下是已确认的目标边界，不表示当前实现或公开发布已经完成。

### 整体分层

```text
平台宿主          HappyPianistAVP · HappyPianistMac
                        │ 平台装配与交互
共享原生运行时    Shared：PianoStage · Recital · Audio
                        │ 按需消费
产品业务          HappyPianistCore：ScorePreparation · Library
                 RecitalAssets
                        │ 按需组合
专业能力          PianoNotation · ScorePerformance · PianoPerformance
                 MusicTranscription（后续）
                        │ 消费必要基础能力
独立基础          MusicXML · MIDIFile · MusicCore · MIDIIO
```

上图表示逻辑职责层级，不是完整编译依赖图；产品可直接消费所需基础包，无须经过不相关的引擎。
`ScorePerformance` 与 `PianoPerformance` 是独立 PianoPerformance package 的两个单向 target，数值求解依赖只属于引擎 target。Shared 的既有双端编译机制继续复用；业务 target 与目录按真实消费者核实后迁移，不机械拆包。
当前仅落地 R1 欣赏及共用专业能力；旧产品功能已按[路线图](roadmap.md)归档退役，不预建后置业务 target。
`MusicTranscription` 属于后续记谱功能，不在本轮预建。实施步骤由[独立架构重构](../.github/features/architecture-refactoring/idea.md)管理；下方现状章节在实际迁移验收后更新。

<a id="target-package-boundaries"></a>
### 模块的最终定位与依赖

| 模块 | 唯一职责 | 目标依赖边界 |
| --- | --- | --- |
| MusicXML | 忠实读写 MusicXML/MXL，拥有类型化格式文档、格式专有解析与语义、分谱筛选、文档结构处理及验证；保留原值、精度与源身份 | 必要压缩库（现为 ZIPFoundation）；不依赖 MusicCore 或其他音乐包 |
| MIDIFile | 忠实读写 SMF，保留轨道、通道、时基、事件与元数据 | 不依赖其他音乐包或实时设备 |
| MusicCore | 格式中立的音高、节奏、谱表、声部、小节、记号、时间、身份及共享音乐规则 | 不依赖具体格式、引擎、平台 I/O 或产品 |
| MIDIIO | 实时 MIDI 通信、端点、事件、时间戳及设备资源生命周期 | 平台 MIDI API；不依赖文件格式或音乐语义包 |
| PianoNotation | 消费通用书写事实，完成钢琴排版、字形、几何、绘制与视觉导出 | MusicCore；不依赖具体文件格式、演奏准备或练习 |
| MusicTranscription（规划） | 从演奏事件推断可审查的乐谱，保留来源与不确定性 | 必要的 MIDIFile、MusicCore；不依赖绘制、文件写出或产品会话 |
| ScorePerformance | 中立演奏计划、物理击键事实、已选规划结果、时间与事件调度 | MusicCore 等必要中立值；不依赖具体格式、求解器、练习会话或平台宿主 |
| PianoPerformance | 与具体角色资产解耦的钢琴手别、指法、接触及连续动作规划能力 | ScorePerformance、必要 MusicCore 与数值依赖；不依赖产品会话、文件格式或渲染宿主 |
| HappyPianistCore | ScorePreparation 映射已解析的类型化格式事实、选谱、书写与中立演奏准备；Library 负责曲库业务；RecitalAssets 承载共享的资产配置合同 | 按实际 target 职责使用基础包和专业能力，不反向依赖宿主 |
| Shared | 双端复用钢琴组件、原生舞台与演奏回放、采样及音频资源协调 | 消费准备结果、专业能力与平台原生 API；不依赖任一 App 宿主，不承担研究生成 |
| HappyPianistAVP | App 装配、空间交互与平台资源生命周期 | 按需消费业务、记谱与共享原生运行时；不重新实现领域规则 |
| HappyPianistMac | Mac 窗口、相机与研发入口 | 按需消费共享原生运行时，不依赖 AVP 宿主 |
| RealityKitContent | 独立手部素材的原生导入验证 | 仅测试目标依赖，不参与正式欣赏运行时 |

MusicXML、MIDIFile、MusicCore、MIDIIO 四个基础包互不依赖；独立不等于拒绝合理的系统 API 或第三方工具库。
ScorePerformance 的目标职责包含归档值既有版本的纯一致性校验；未来产品默认不能静默改变历史合同，产品生成策略、通用求解算法与来源/键盘/归档整链认证仍由各自实际所有者负责。
格式模型忠实表达具体文件，通用模型表达音乐本身；转换及产品策略在上层显式完成，优先复用现有适配入口，不预建 Adapter SPM。
MusicXML 独立提供已支持的格式声明、缺省与作用域、源端点关联、属性恢复、筛选及反复/导航结构结果。XML 的 number、type、继承及源配对规则只有 SDK 一处实现；MusicCore 接收已解释、已关联的中立事实，不再次解析格式字符串。
MusicCore 保留中立音高、节奏、跨度与 occurrence 规则，包括精确显示时值推断，不从单 part 自动造双谱表；必要的钢琴显示默认由 ScorePreparation 或 PianoNotation 的实际钢琴布局显式提供。选谱、力度/速度取舍等产品策略由实际产品所有者提供。PianoNotation 消费中立记谱语义与布局约束，保留钢琴排版能力，不解释 XML 属性。必要的 opaque provenance 仅保留真实身份或归档用途，不能驱动音乐或绘制行为。
ScorePreparation 只消费类型化格式结果，完成模型映射、产品选择及业务编排，不扫描 XML 节点、重建 parser 或接管格式语义。格式模型与中立模型可以表达不同层次的事实，但不得复制同一规则、双向维护同义模型或保留兼容转发。
原始字节、不可变来源、未知内容、精度与身份按真实保真需求保留；整棵源树、索引及内部事件流按实际消费者与容量收敛，不强制作为永久公开层，也不能替代已有类型化能力。MusicXML 保持零 MusicCore 依赖，不新增共享底层包绕过边界，不因钢琴产品范围丢弃既有合法非钢琴能力。
当前架构纠偏只保全既有支持子集，不扩展完整 MusicXML 标准或新增 writer；目标中的读写能力按实际实现阶段验收。
记谱与演奏推断不是读写文件的隐含副作用；曲库文件事务和静态看谱无需实际播放、设备、指法或接触求解，实际 target 依赖闭包也不能引入这些无关能力。完整演奏与动作准备由需要它的欣赏、离线工具等装配点显式组合。
离线工具和测试是独立消费者，不得成为生产依赖。
具体包、target、公开 API 和支持平台以实际复用、独立测试及发布验收决定，不把概念层级机械拆成包。
MusicXML 的长期通用格式支持目标与当前钢琴记谱 Feature 的验收范围分开；公开发布、平台扩展及许可核对另行实施。

<a id="host-source-organization"></a>
### App 宿主按功能组织源码

按产品功能与实际平台职责组织同一宿主内的 Swift 源码，不再采用顶层 Models、Services、ViewModels、Views 横向分组。界面、局部状态、值类型和必要的副作用在所属功能内靠近放置；复杂功能再按真实子职责细分。现有 MVVM 类型可在确有价值时保留，不把目录名、ViewModel 或 protocol 作为强制架构层。

当前 AVP 源码在三个功能目录内平铺：

```text
HappyPianistAVP/
├── App/             # Scene、装配与跨功能状态
├── Library/         # 曲库窗口及曲目操作
└── Recital/         # AVP 欣赏 Volume 与窗口交接
```

`HappyPianistMac` 的 `HappyPianistMacApp.swift`、`MacRecitalView.swift` 与 `RecitalCamera.swift` 保持根目录平铺。两端共享能力仍归 Shared/独立 package；独立动作研究归实际研究 target。禁止将本来应共享的算法复制进功能目录，禁止将功能内重新划为四类横向树；真正的模块独立性由 target、公开接口和依赖门禁证明，不由文件夹层级证明。
两个 App 继续由原 Xcode 文件系统同步组递归编译宿主与 Shared；`HappyPianistAVP/App` 只放源码，独立的 `Resources/App` 资源组及 `Info.plist` 装配不随目录归位改变。

本轮迁移、源文件身份及行为等价验收由[架构计划 P4-T3](../.github/features/architecture-refactoring/plan-p4.md#p4-t3)负责。

<a id="architecture-quality"></a>
### 架构质量判据

| 原则 | 可检查的结果 |
| --- | --- |
| 单一职责 | 每项规则、状态及副作用有明确所有者；模块存在理由可用实际输入、输出与消费者解释 |
| 功能内聚 | 宿主源码按功能及真实平台职责聚合；不存在全局四类横向分组、功能内机械复刻的四层目录或无用途的抽象层 |
| 单向最小依赖 | manifest、target 图、源码 import 和公开类型符合职责边界，无环、越层依赖、隐式重新导出及测试依赖泄漏；不用无关能力也能独立构建与使用 |
| 事实唯一 | 原始文件、书写事实、实际演奏及显示几何按各自语义保存，以稳定身份连接；同一可写业务事实只有一个 owner，每次实际播放只有一个权威时钟 |
| 实现唯一 | 同一音乐规则、布局、演奏解释与规划不在不同入口平行实现；替代后删除无消费者的旧实现及桥接 |
| 独立演进 | 去掉产品代码仍可调用独立包的既有类型化能力；仅独立编译不算通过，外部消费者及独立功能测试证明能力未转移或缩水 |
| 克制抽象 | 只有实际职责、能力缺口或可验证的独立复用收益才增加依赖、协议、层或包；不以拆包数量、过度设计或兼容双轨代替质量 |

架构验收不仅检查无循环，还要用真实消费者验证边界，核对书写语义、实际演奏、来源身份、视觉与资源行为不退化。

<a id="independent-capability-contract"></a>
### 独立能力保全

移除 HappyPianistCore 与宿主后，MusicXML 仍须独立提供全部既有类型化格式能力；外部消费者不必重解析 XML。ScorePerformance 移除求解器后仍能表达真实计划并完成调度；PianoStage 移除 Recital 业务后仍保有原生钢琴的几何、机构与所属资源生命周期。专业引擎、共享运行时和研究工具按各自职责提供实际能力，不以把算法搬回产品或宿主换取无依赖。
按[独立能力验收](testing.md#independent-capability-acceptance)核对公开消费者、语义能力与真实接线；编译图、目录归位或产品回归单独通过均不能代替此判据。
统一音乐事实与演奏数据流详见[目标音乐数据流](data-flow.md#target-music-flow)。
MusicXML 在 P1 冻结版本中对 MusicCore 的耦合、整改依据和核销条件见 [P0 补充审查](../.github/features/piano-notation-engine/audit-p0-package-independence.md)；该审查保留历史问题，当前源码边界以下文为准。
实施与最终验收归[架构计划 P2-T1](../.github/features/architecture-refactoring/plan-p2.md#p2-t1)，不重复开启原记谱 P0。

## 现有模块与所有权

| 范围 | 职责与入口 |
| --- | --- |
| AVP host | `HappyPianistAVPApp` 定义 Scene 并稳定持有 `LiveAppGraph`；Graph 装配依赖，拥有曲库欣赏请求、源解析及窗口返回命令。 |
| 曲库 | `SongLibraryViewModel` 编排选择与导入；文件事务及索引由共享包维护。 |
| [R1 欣赏](../Shared/Recital/) | 每个宿主只持有一个 `RecitalSession` 与一座 `RecitalSpatialRuntime` 舞台。`RecitalArchiveLoader` 校验同源归档，`RecitalAudioPlayer` actor 拥有音频文件、播放图及样本时钟。 |
| [Mac 欣赏](configuration.md#mac-recital) | `HappyPianistMacApp` 只装配内置演出。`MacRecitalView` 用 RealityView 呈现，视角只移动相机。 |
| 曲谱准备 | `ScorePreparationService` 提供独立书写准备与分阶段演奏输入；欣赏和离线工具显式组合手别、演奏事实、专业规划及实际记谱关联。 |
| 空间呈现 | [PianoStage](../Shared/PianoStage/) 的 `GrandPiano` 绑定原生琴键、制音器和踏板；欣赏运行时按实际时钟驱动机构并呈现人物动作。 |

两个 App target 直接编译 [Shared](../Shared/) 下的同一份源码，不从彼此的目录挑文件，也不另发 Swift 包。
[PianoStage](../Shared/PianoStage/) 独占钢琴几何合同、原生实体绑定和机构；`Recital/` 管会话、曲目归档、播放进度和乐谱，其中 [Stage](../Shared/Recital/Stage/) 管人物与钢琴的舞台组合、光柱及触点呈现，[Motion](../Shared/Recital/Motion/) 读取已有动作和可选的离线触点。两端复用同一时钟实现，每次独立演出仍拥有自己的实际音频样本时钟；触点在对应琴键的局部坐标中显示，不参与驱动琴键、求解或运行时碰撞。
[Audio](../Shared/Audio/) 提供钢琴采样图和离线渲染。两端构建共用音乐与舞台装配脚本。
AVP 的 `LiveAppGraph` 是唯一可观察的请求所有者，曲库与欣赏视图读取同一个实例的实时身份，交接同一座舞台。
共享 `RecitalSession` 接收通用呈现、来源加载与播放意图，拥有本次演出的状态和取消范围，不持有曲库请求或窗口命令。
AVP 的曲库解析与 Volume、Mac 的窗口与相机各留在宿主；两端保留独立进程内的会话和资源。
原生动作生成、手骨架、键面接触与蒙皮测量的四份研究实现归现有 `HappyPianistAVPTests/Recital/`，只由 AVP Host 测试编译，通过既有 `@testable` 入口消费共享算法与原生绑定；两个 App 均不编译这些实现。
生产链使用的 `RecitalSkinSurface` 捕获、原材料身份和蒙皮读取继续留在 Shared；`RecitalPoseSampling` 仍由正式完整动作和 Debug 研究回放共用。Debug 只读取已有候选，不承担生成或测量。
`PianoGeometry` 保留唯一的真实键盘、键程、踏板与制音器值合同；`GrandPiano` 只绑定传入的原生琴实体并应用键深／踏板深度，不处理曲目时序、人物或归档。
两者不引用 Recital。几何校验和原生绑定使用各自的错误，现有资源解析、舞台加载及研究键面捕获入口才映射为原欣赏错误；资源编码、机构数学与各自校验阈值保持不变。

`Packages/MusicCore` 是独立、无外部依赖的音乐事实包：共享书写音高、节奏、谱表属性、来源与 occurrence 身份及记谱输入。
`Packages/MusicXML` 的当前 manifest 仅依赖 ZIPFoundation，公开模型与格式实现使用 SDK 自有类型，保留现行支持的格式语义、验证、分谱筛选及结构展开。
`ScorePreparation` 消费类型化结果并映射到 MusicCore，拥有产品的钢琴归并、选择、手别输入映射与演奏解释。格式中立的手别路由算法由 PianoPerformance 持有，由实际演奏装配点调用；静态准备保留书写手别声明，不执行自动手别分配。
P1 冻结版本中的 MusicXML → MusicCore 耦合已移除；P2-T1 已按[本次验收边界](../.github/features/architecture-refactoring/plan-p2.md#p2-t1-acceptance)完成有界核销，原纸面严格 Red、Host 失败及未验设备条件仍保留。
`Packages/PianoPerformance` 提供 `ScorePerformance` 与 `PianoPerformance` 两个 target/product。前者唯一持有归档计划、物理 stroke/owner、已选规划值及 schema 3/v6/planning v2 的纯一致性校验；依赖仅含 MusicCore 与 Foundation。上层显式把 MusicXML order 映射为中立顺序，产品解释 profile 引用该值合同的身份常量。后者拥有指法、联合手别、机械时序、运动学、接触和连续轨迹求解，仅消费中立值与数值依赖（含私有 C target `CPianoContactQP`）。
中立速度积分、时值解释结果表、演奏时间线、范围恢复、调度与接触时间线由 ScorePerformance 持有。MusicCore 持有动态曲线插值、邻音级计算和整数时值分配；产品保留声明选择、解释参数及不足时长处理。ScorePreparation 选择来源速度声明并准备事实，Shared/Audio 将已调度通道事件编码为 SMF。旧练习 step/guide 已退出。专业引擎独立于曲谱准备；离线导出直接投影规范物理计划，旧 hand/release/gate 改写路径已退役。ScorePreparation 与 Library 的实际 target 均不依赖 PianoPerformance 或 CPianoContactQP。
`Packages/MIDIFile` 是无 package 依赖的 SMF 编码包，使用 AudioToolbox；不依赖实时 MIDI、记谱或产品准备。现有欣赏播放由共享准备层提供确定时基及已排序的通道事件。
`Packages/MIDIIO` 是独立、无 package 依赖的实时 CoreMIDI 通信包；设备事件、端点、时钟与资源生命周期不依赖 SMF 或产品诊断。独立保留，不链接到当前欣赏 App。
`Packages/PianoNotation` 是独立原生 SwiftUI 钢琴记谱包，仅依赖 MusicCore；统一持有排版、字形、几何、渲染与 Bravura 资源。
`Packages/HappyPianistCore` 的实际依赖以 `Package.swift` 为准：`ScorePreparation` 只依赖 MusicXML、MusicCore 和 ScorePerformance，拥有钢琴分类与选择、书写映射、演奏解释及中立物理击键事实生成。`prepareWritten` 从真实书写内容建立静态投影，不要求可演奏音符或演奏计划。准备层使用 MusicCore 的 3840 ticks/quarter；传入已解析谱面须使用该时基，独立 MusicXML SDK 的自定义时基不受此产品约束。完整演奏由 Shared/Recital 与 PerformanceExport 显式调用 PianoHandRouter、生成事实并按需专业规划，最后关联真实演奏投影；准备 target 不导入专业引擎。跨包记谱集成测试消费 PianoNotation，确需验证完整组合的测试显式依赖 PianoPerformance。
`RecitalAssets` 为仅依赖 Foundation 的独立 target，承载已有舞台配置、文件身份、路径及研究资产校验；双端与离线工具直接消费该合同。
`Library` 的导入事务只调用 MusicXML 文件入口安全校验，不执行完整曲谱解析、演奏准备或数值规划。曲谱路径解析错误由 Library 自己表达，文件校验仍使用现有 SongFileStore；实际 target 只依赖 MusicXML 及其压缩依赖，不链接 MusicCore、ScorePreparation 或专业求解器。
书写投影只映射一次，演奏投影复用书写事实与来源诊断，并按实际展开结果重建 occurrence 及演奏时间域关联；不二次合流诊断或借用书写 tick 代替实际演奏位置。`project(performancePlan:)` 只接受同一准备结果的来源身份及中立音乐事实，允许专业规划更新计划标识和物理结果，不允许替换乐谱、演奏次序或音乐事件。来源身份由真实 songID 与同次受限读取所得原始 XML/MXL 字节的 SHA-256 组成，准备结果不虚构曲库导入元数据。静态谱面按 [P2-T4](../.github/features/architecture-refactoring/plan-p2.md#p2-t4) 使用普通 import 的独立消费者核验完整编译和链接闭包。
独立应用诊断模块及日志菜单已退役；真实错误反馈和必要的领域测量仍由实际消费者负责。
共享包不能反向依赖 AVP host；View 可持有自身的呈现状态，
跨 Scene 或长生命周期业务状态必须有明确唯一 owner。

## 现有用户流程

曲库保留平面 Window，中央由 `LibraryStagePreview` 的 RealityView 呈现静态三维人物和钢琴。
`LiveAppGraph` 为已有 `RecitalArchiveLoader` 注入一个舞台配置入口。加载者只解析一次不可变的包内配置及资产，`RecitalSession` 通过 `RecitalSpatialRuntime` 只加载一次当前实际钢琴、人物和照明。曲库与欣赏各有系统窗口和 RealityView，但交接同一组实体，不因曲目或动作版本变化重建舞台。
预览随窗口布局等比适配，独立于所选曲目，只呈现静止舞台，不准备音频或启动逐帧动作；曲库根视图由实际呈现状态统一决定三维舞台可见性：曲谱选择 Popover、文件导入、曲目删除确认、导入冲突及错误提示出现时隐藏实体，全部关闭后恢复同一舞台；不重复加载资产；切往欣赏时转交，离开曲库且不进入欣赏时释放。
曲目由原生曲谱选择 Popover 或上一首／下一首按钮选择，显式导入 MusicXML；删除非内置曲目须确认。
底部在所选曲目旁提供「欣赏」，打开当前请求对应的原生 Recital Volume。
Recital 使用 value WindowGroup，把每次欣赏请求的 UUID 绑定到系统窗口；打开和关闭均指定同一 UUID。
旧窗口只读取自己的请求，替换后只退出自身；所有窗口继续共用唯一会话与舞台，不并行播放多份演出。
通过同一个曲库解析器取得实际谱面，以 SHA-256 匹配演出归档；无匹配归档则仅呈现明确标注的静态人物和钢琴。
共同基准曲优先从 `R1Recitals.bundle/SeedScores` 进入曲库，曲库读取谱面，欣赏从同版原生演奏计划和统一音源生成音频。
无同版动作时人物保持静态，琴键、制音器和踏板仍由同一采样时钟驱动；完整音乐、乐谱与人物动作分别验收。
Volume 在上前沿以单一原生玻璃 Ornament 承载完整控件面板（锚点 `topFront`，内容按 `bottomBack` 对齐向外展开）；以可识别的系统按钮、60 pt 以上命中区和原生 Slider 提供播放／暂停、重播、进度、乐谱、真实大小、琴键提示、音符光柱与实际比例。曲目只在曲库选择；欣赏固定正常速度，使用系统音量，不提供静音、音量、日夜切换或独立素材说明面板。不另开平面控制窗。琴键提示可恢复原材质；Mac 和 Vision Pro 共用的光柱仅在开启且绑定曲目时挂到钢琴，关闭或交接时移除。二者都不改动作、琴键几何或音频时钟。
保留系统底板、窗口拖动条与原生表面吸附。真实大小时，未吸附状态根据实际中央 C 键高度及系统授予的底部绘制余量降低整个舞台，使窗口条尽量接近琴键；吸附后让舞台最低点与 Volume 底面贴合，不延伸到表面以下。高度控制以推荐位置为基准微调（最多上下各 30 cm，实际范围受系统余量约束），只移动共享舞台根实体。共享空间内不读取佩戴者身高或现实地面绝对坐标，不使用额外 ARKit 会话、权限或自定义窗口条。
曲库与 Volume 分别打开和关闭，不在两种窗口样式之间使用 pushWindow 继承姿态；Volume 使用重力对齐。
进入时由当前 Volume 的 active 确认关闭曲库；返回时先打开曲库，待曲库 active 后按原 UUID 关闭 Volume。
关闭欣赏回到曲库后再选择新曲，先释放旧音频，再装入新归档；取消代次阻止过时结果写回。返回或窗口消失时取消观察、排空资源交接并关闭音频图，
进入后台则暂停。每次呈现另有身份；宿主先同步结束所属呈现并排入清理，再发出返回命令，旧窗口的延迟退出不会清理重开的会话。交接时取消旧帧请求、恢复琴键与人物静止状态和材质、移除旧谱纸；新曲目只绑定其演奏事实，谱纸只随书写谱面改变而生成。动作版本切换保留同一谱纸和音频时钟。

欣赏 Volume 只从已选择舞台装配人物和钢琴；音乐归档不能自行加载模型、钢琴或另一个导入合同。
归档加载者核对受控配置引用的独立人物导入合同；`RecitalSpatialRuntime` 再检查合同内已知部件、完整骨架与形态映射、静止矩阵和琴键机构，
同一份加载期绑定直接交给姿态消费者，不保存全局网格内容缓存。
缺少完整动态绑定的人物只通过静态模型／骨架检查，不实例化人物姿态驱动；钢琴机构仍使用实际几何。
正式完整动作保持原质量门，并绑定当前 `physicalIdentity`；Debug 研究动作保留独立范围和缺陷，复用同一姿态发布与音乐时钟，不能提升正式可信级别。
原生 System 每帧至多发起一个音频样本位置请求；写回前核对曲目与资源代次。
琴键、制音器、踏板与人物读取同一个音频位置。人物由唯一 Track 采样完整局部 TRS 与实际形态通道；局部旋转使用 SLERP，平移和形态权重线性插值。
非根关节的平移必须在可信骨架合同中明确允许；离线验收和原生发布消费同一采样结果。
按显式骨架路径和源／原生通道映射写入；采样错误进入现有停止与错误反馈链，不能保留旧人物而继续推进琴键。
加载时停止导入动画，不选择 USD 的任意首条动画，也不另建时钟。
正式 Volume 只加载人物、钢琴和必要照明；原房间研究由 Feature 归档保留，不进入原生加载链。
每个异步加载阶段都检查取消、曲目身份与代次；失败或停止清理当次已加载引用。
依据实体可见包围盒及 RealityView 局部坐标对人物和钢琴统一等比缩放；普通预览居中，真实大小按上述高度规则放置；舞台保持固定初始朝向，按该朝向的实际包围盒确定尺寸；用户通过真实空间中的头部移动观察，模拟器验收通过 Roamer 改变头部位姿，不再提供 App 内的预设视角。真实大小使用原生动态窗口缩放及物理尺寸补偿，优先保持源资产米制比例；仅使用系统允许的窗口尺寸和已授予的绘制余量，无法容纳完整 1:1 模型时显示实际比例。展示变换只作用于共享舞台根实体，不改变物理求解坐标，也不套用浏览器相机。
切曲先清理旧演奏绑定、帧请求和呈现投影，再将新曲目绑定到同一舞台实体；退出且不进行窗口交接时取消在途请求、移除 System 组件并释放模型和形态引用。
已有实际 Float 层级与 GPU 几何对照，完整双手演出、材质／法线表现、长期资源预算和真机体验仍未验收。
萨蒂是共同音乐基准，完整人物演出尚未通过最终验收；隔离静态人物、短研究样例或 SDK 动画探针不能作为正式演出。

浏览器演奏及 TypeScript/Three.js 工具链已退役，历史研究保留在 Git 与 Feature 证据中。
独立开发工具归入 `Tools/`：[PerformanceExport](../Tools/PerformanceExport/README.md) 消费 Swift 核心生成演奏事实。
双端欣赏共享 `PianoSamplerGraph`、YDP 音源和 MIDI 事件构造；离线图在接线前进入手动渲染模式，销毁前不切回实时硬件模式。
`RecitalAudioPlayer` 拥有临时 CAF、输出图及唯一源样本时钟；同步音频文件及图操作由原串行执行器承载，不阻塞 Swift 协作执行器。
仅播放时创建输出图，暂停、曲终及关闭时释放；有效读数成对保存源样本位置与呈现时间，系统先停图导致时间不可用时保持最后有效值。恢复从实际呈现位置继续，不跳过尚未呈现的缓冲尾部。
播放中 seek 只更换调度片段，保留当前图。图变化通知携带实际 engine 身份，回到播放器后才清理；完成回调另核调度代次与图／节点状态，停止回调不能当作自然曲终。
AVP 音频会话由该播放器唯一写入：激活成功后取得所有权，停止 I/O 并释放图后显式停用，停用失败保留错误反馈。
visionOS 27.2 失活通知读取系统提供的 Context，区分系统失活与 App 自己的停用；需要暂停的音频变化保持暂停，等待用户显式恢复。媒体服务重置监听随已加载内容取消，不让旧任务恢复新输出。
实际验证及未覆盖条件见[音频测试](testing.md#原生-r1-欣赏)；R1 保留完整演出的实际音路、音画与专业质量验收。
`Tools/Build/` 负责构建装配和工程检查，`Tools/Testing/` 负责测试启动与录制验收；钢琴直接维护[正式资产](../Resources/Piano/README.md)，人物制作归入 [Tools/Performer](../Tools/Performer/README.md)，乐曲编辑及演奏导出归入 [Tools/PerformanceExport](../Tools/PerformanceExport/README.md)。
`Resources/Piano/` 和 `Resources/Performer/` 分别拥有模型及标定，`Resources/Music/` 按乐曲集中所有来源版本及辅助资料。App 仅打包所需 USDZ、许可明确的演奏归档、音源及 UI 资源；本地研究 MusicXML 仅 Debug 打包，源码和其他辅助资料不进入 App。
人物离线转换及测试归 `Tools/Performer/native/` 和 `Tools/Performer/tests/`，手部与光照素材生成入口归 `Tools/`。
原生候选直接接入现有欣赏会话，正式演出仍遵守同版完整验收。
未来产品形态与阶段见 [Roadmap](roadmap.md)。

## R1 原生收敛方向

配置选择、原生装配与音乐采样时钟已共用；下列运动求解和完整质量收敛仍属于后续工作。
复用现有 SwiftPM 边界：谱面、音乐时序、离散指法和平台无关规则留在共享核心；
RealityKit 的 IK、骨骼、物理与资源对象由原生宿主持有；呈现消费唯一演奏事实和时钟。
Blender 及现有转换器继续负责资产制作，不为纯 Swift 重建成熟工具。

原生能力与现有自研算法用相同资产、输入和实际困难动作对照，先证明可达性、接触、连续性与成本，
再决定替代边界；文档存在或单个骨骼命中不证明框架能完成双手演奏。
正式核心算法保留一个所有者，已通过替代的旧实现和无消费者分支同步清理；
冻结的历史源码与失败证据可以保留，但不继续作为第二套运行时维护。
本地离线计算优先；纯值输入输出保持清楚即可，不为未来服务器预建网络协议、服务或兼容层。

### 角色与演奏能力分离

演奏者是资产，不是独立的演奏系统。当前仅接入 Rain；先通过单人物完整演出和多曲目泛化，再研究人物泛化。
保留现有物理身份、骨骼标定与演奏事实的职责分离，不为尚未出现的第二人物或算法提前建设通用框架。
角色骨骼语义随模型身份固定；求解器使用导入的原始蒙皮与逆绑定，而非复刻 Blender 控制器。解剖层级与导入层级不同时保持静止世界矩阵，将求解姿态映回真实骨架。制作工具仅用于资产更新；不作为演奏生成的依赖。

| 输入与所有者 | 原生消费者 |
| --- | --- |
| `RecitalStageConfiguration`：模型、标定、许可、独立合同与整体展示变换 | `RecitalArchiveLoader` 校验后产生不可变 `LoadedRecitalStage`；曲库静态预览、欣赏与离线导出共用同一选择。 |
| `ScorePerformancePlan`：完整音符、物理击键、小节、力度与踏板 | 唯一音频播放器提供采样时钟，乐谱与原生键盘机构同步消费。 |
| 独立动作结果：完整动作或有明确区间的研究候选 | `RecitalPerformerPose` 发布同版局部骨态，现有 RealityKit System 更新；没有动作就保留明确的静态人物。 |

动作生成与呈现分离；先按独立架构计划收敛现有职责与真实消费者，保持算法行为和暂停证据；架构验收后再恢复 Rain 的接触、连续动作及音乐表现研发。

- 由既有装配点选择当前配置，加载原生资产、标定及独立可信导入合同，生成同一份经过校验的会话输入；静态预览、规划导出和演出不得各选一套人物或钢琴。配置复用实际资源与标定数据，不复制真源，不以曲名或人物名推断身份。
- 区分物理标定与表现参数：尺度、骨架、坐姿、足底、琴键／踏板几何及影响动作的表达参数变化，重新计算对应派生结果；仅整体舞台刚体变换、材质或灯光等不影响接触的调整直接呈现。人物保留原始人体尺度和比例；按角色优先调整琴凳高度及前后位置，确有需要再调整钢琴键盘离地高度。不得改变琴键宽度、间距或键程来迁就角色；实际座椅、琴键及踏板几何变化须重新标定，不得复用旧动作。
- 曲谱身份、演奏计划、音乐规则及播放时钟不属于人物资产；更换角色不改变既定的音乐事实。
- 角色数据拥有原生 USDZ、语义骨骼映射、绑定姿态、身体尺度、关节活动域、手指与有效指腹接触几何、坐姿及足部标定、蒙皮和表情通道、来源与许可。以实际模型和真实琴键为准，不假定骨名、骨数或人体比例一致。
- 指法与连续动作的**算法共享，结果按角色求解**。根据真实手长、跨度、腕臂比例、关节域与接触反馈选择可行指法并求解身体动作；尊重谱面明确的手别／指法等硬约束，不以改音、移时、拉长骨骼、超关节域或直接复制另一人物的局部旋转掩盖不可达。表达意图共享，具体姿态和形态由角色能力适配。
- 资产与运行时的骨骼／形态映射须经过实际导入验证。角色相关的派生指法、接触和动作结果绑定曲目、计划、角色模型、标定及琴键几何等实际输入身份；换角色后重新校验或计算受影响结果，不继承旧角色的验收、骨骼索引或在途异步结果。音频、乐谱与共享音乐事实不因角色切换而复制。
- 原生呈现复用现有 RealityKit ECS 与资源生命周期。Component 持有实体需要的绑定及运行状态，System 按真实演奏时钟更新；重计算不在逐帧路径，核心规划保留纯值输入输出。优先使用当前 Apple SDK 的骨骼、动画、IK、物理和渲染能力；仅为同条件实验证明的缺口保留自研。Swift Protocol 仅用于有实际不同实现的行为边界，不为配置数据套协议层。
- 新角色通过独立资产、数据标定及通用映射接入，不能增加按人物名称分支的演奏引擎或永久平行求解器。成熟许可资产优先；配置选择不等于可信导入，正式发行只接受独立验证且许可明确的资源。本地受限研究资产不得进入发行包。只有 Rain 多曲目泛化通过、后续人物研究获得明确范围后，才用第二个不同骨架的真实角色检验共享实现；当前不预建通用插件注册框架、SPM、网络服务或多演员调度框架。

当前优先使用已有装配、音乐与回放入口完成 Rain 的连续短段、整曲和多曲目泛化。
不新增终端用户角色编辑器、多人同场演奏或与当前演奏无关的通用框架。
资产准入、个体动作适配与同版导入的实施判据由 [R1 Feature Plan](../.github/features/r1-recital-performer/plan-p1.md) 管理。

## 跨模块契约

- 曲谱解释、演奏时钟与渲染之间的数据方向见[数据流](data-flow.md)。
- 持久化、导入事务、恢复及隐私见[存储](storage.md)。
- SDK、原生资源、工具链和权限见[配置](configuration.md)，验证见[测试](testing.md)。

具体文件、调用者和实现以 CodeGraph、源码及有效构建配置为准。
