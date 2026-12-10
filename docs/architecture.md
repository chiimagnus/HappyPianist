# 架构

HappyPianist 的正式运行时是原生 visionOS App；共享 Swift 包承载曲谱、演奏、练习和曲库逻辑。
可选 Python 服务用于音乐生成和陪伴决策，不是正式产品入口。

<a id="target-architecture"></a>
## 长期目标架构

HappyPianist 是由独立音乐基础设施、专业引擎和产品业务组合而成的原生应用。
移除 App 宿主后，通用音乐包仍有独立使用、测试、演进和公开发布的价值。
以下是已确认的目标边界，不表示当前实现或公开发布已经完成。

### 整体分层

```text
产品与平台呈现    HappyPianistAVP · RealityKitContent
                        │ 装配与呈现
产品业务          HappyPianistCore
                 曲库 · 格式适配 · 演奏准备 · 练习 · 诊断
                        │ 按需组合
专业引擎          PianoNotation · MusicTranscription · PianoPerformance
                        │ 消费必要基础能力
独立基础          MusicXML · MIDIFile · MusicCore · MIDIIO
```

上图表示逻辑职责层级，不是完整编译依赖图；产品可直接消费所需基础包，无须经过不相关的引擎。
`MusicTranscription` 与 `PianoPerformance` 是规划中的职责，不要求现在新建 SPM。

<a id="target-package-boundaries"></a>
### 模块的最终定位与依赖

| 模块 | 唯一职责 | 目标依赖边界 |
| --- | --- | --- |
| MusicXML | 忠实读写 MusicXML/MXL，保留格式字段、文档结构、精度、来源及验证结果 | 必要压缩库（现为 ZIPFoundation）；不依赖 MusicCore 或其他音乐包 |
| MIDIFile | 忠实读写 SMF，保留轨道、通道、时基、事件与元数据 | 不依赖其他音乐包或实时设备 |
| MusicCore | 格式中立的音高、节奏、谱表、声部、小节、记号、时间、身份及共享音乐规则 | 不依赖具体格式、引擎、平台 I/O 或产品 |
| MIDIIO | 实时 MIDI 通信、端点、事件、时间戳及设备资源生命周期 | 平台 MIDI API；不依赖文件格式或音乐语义包 |
| PianoNotation | 消费通用书写事实，完成钢琴排版、字形、几何、绘制与视觉导出 | MusicCore；不依赖具体文件格式、演奏准备或练习 |
| MusicTranscription（规划） | 从演奏事件推断可审查的乐谱，保留来源与不确定性 | 必要的 MIDIFile、MusicCore；不依赖绘制、文件写出或产品会话 |
| PianoPerformance（候选） | 钢琴手别、指法、接触及连续动作等可复用规划能力 | 按 R1 实际算法契约确定最少依赖，不依赖产品会话或渲染宿主 |
| HappyPianistCore | 曲库事务、格式适配、演奏解释与准备、练习、诊断及业务状态 | 按实际 target 职责使用基础包和专业引擎，不反向依赖宿主 |
| HappyPianistAVP | App 装配、原生空间与界面呈现、平台资源生命周期 | 按需消费业务、记谱与原生资产；不重新实现领域规则 |
| RealityKitContent | 原生空间资产及其资源契约 | 不承担音乐语义、会话或产品业务 |

MusicXML、MIDIFile、MusicCore、MIDIIO 四个基础包互不依赖；独立不等于拒绝合理的系统 API 或第三方工具库。
格式模型忠实表达具体文件，通用模型表达音乐本身；转换及产品策略在上层显式完成，优先复用现有适配入口，不预建 Adapter SPM。
记谱与演奏推断不是读写文件的隐含副作用；静态看谱无需实际播放或连接设备。
离线工具和测试是独立消费者，不得成为生产依赖。
具体包、target、公开 API 和支持平台以实际复用、独立测试及发布验收决定，不把概念层级机械拆成包。
MusicXML 的长期通用格式支持目标与当前钢琴记谱 Feature 的验收范围分开；公开发布、平台扩展及许可核对另行实施。

<a id="architecture-quality"></a>
### 架构质量判据

| 原则 | 可检查的结果 |
| --- | --- |
| 单一职责 | 每项规则、状态及副作用有明确所有者；模块存在理由可用实际输入、输出与消费者解释 |
| 单向最小依赖 | manifest、target 图、源码 import 和公开类型符合职责边界，无环、越层依赖、隐式重新导出及测试依赖泄漏；不用无关能力也能独立构建与使用 |
| 事实唯一 | 原始文件、书写事实、实际演奏及显示几何按各自语义保存，以稳定身份连接；同一可写业务事实只有一个 owner，每次实际播放只有一个权威时钟 |
| 实现唯一 | 同一音乐规则、布局、演奏解释与规划不在不同入口平行实现；替代后删除无消费者的旧实现及桥接 |
| 独立演进 | 格式内部变更不迫使无关引擎跟随修改；最小外部消费者、独立测试与版本契约证明可复用性 |
| 克制抽象 | 只有实际职责、能力缺口或可验证的独立复用收益才增加依赖、协议、层或包；不以拆包数量、过度设计或兼容双轨代替质量 |

架构验收不仅检查无循环，还要用真实消费者验证边界，核对书写语义、实际演奏、来源身份、视觉与资源行为不退化。
统一音乐事实与演奏数据流详见[目标音乐数据流](data-flow.md#target-music-flow)。
MusicXML 当前对 MusicCore 的耦合、整改依据和核销条件见 [P0 补充审查](../.github/features/piano-notation-engine/audit-p0-package-independence.md)；实施安排由相关 Feature Plan 管理。

## 现有模块与所有权

| 范围 | 职责与入口 |
| --- | --- |
| AVP host | `HappyPianistAVPApp` 定义 Scene，`LiveAppGraph` 装配真实依赖；`AppState` 持有全局空间与校准状态。 |
| 曲库 | `SongLibraryViewModel` 编排选择、导入和历史；文件事务、索引和进度由共享包维护。 |
| R1 欣赏 | `LiveAppGraph` 唯一持有 `RecitalSession`；`RecitalArchiveLoader` 校验同源归档，`RecitalAudioPlayer` actor 拥有音频文件、播放图及样本时钟。`RecitalWindowView` 呈现唯一欣赏 Volume 的乐谱与控制，`RecitalVolumeStageView` 拥有当次 RealityKit 资源。 |
| 准备与会话 | `PracticeLaunchViewModel` 管启动、曲谱准备和返回；`ARGuideViewModel` 协调设备、校准与会话。 |
| 练习核心 | `PracticeRoundSessionController` 拥有范围、配置、尝试、评估、指导与小节事实；`PracticeSessionRecorder` 管访问会话的 checkpoint 和最终保存。 |
| 平台输入输出 | AVP adapter 负责 ARKit、接触识别、麦克风和本地音频；独立 MIDIIO 提供 CoreMIDI 事件及输出；Practice 拥有输出度量与产品诊断映射。 |
| 空间呈现 | `ImmersiveView` 装配琴键、高亮、手部和人物 renderer；它们读取运行期事实，不拥有曲谱、练习进度或评分。 |

`Packages/MusicCore` 是独立、无外部依赖的音乐事实包：共享书写音高、节奏、谱表属性、来源与 occurrence 身份及记谱输入。
`Packages/MusicXML` 已拆为格式包，当前仍直接依赖 MusicCore 与 ZIPFoundation，保留源文档的已支持语义、验证、分谱筛选及结构展开，不决定产品的钢琴归并、选择或手别。MusicXML → MusicCore 是待整改的过渡依赖，不符合上述长期目标；现行 manifest 和公共 API 尚未完成分离。
`Packages/MIDIFile` 是无 package 依赖的 SMF 编码包，使用 AudioToolbox；不依赖实时 MIDI、记谱或 Practice。现有播放和 Take 导出由 Practice 提供确定时基及已排序的通道事件。
`Packages/MIDIIO` 是独立、无 package 依赖的实时 CoreMIDI 通信包；设备事件、端点、时钟与资源生命周期不依赖 SMF 或产品诊断。现有 MIDI 1/2 输入与 MIDI 1 输出保留原行为。
`Packages/PianoNotation` 是独立原生 SwiftUI 钢琴记谱包，仅依赖 MusicCore；统一持有排版、字形、几何、渲染与 Bravura 资源。
`Packages/HappyPianistCore` 的实际依赖以 `Package.swift` 为准：Practice 和 Library 消费独立格式包，跨包记谱集成测试消费 PianoNotation。`Practice` 拥有钢琴分类与选择、手别建议、演奏解释及练习逻辑、输出度量及 MIDI 通信诊断映射；Diagnostics 仍拥有记录与持久化。
共享包不能反向依赖 AVP host；View 可持有自身的呈现状态，
跨 Scene 或长生命周期业务状态必须有明确唯一 owner。

## 现有用户流程

正式 App 启动 Library 窗口，从曲库选曲或导入 MusicXML，选择钢琴模式并完成必要准备，
进入 Practice 窗口。校准和练习使用同一个 mixed ImmersiveSpace。
空间实体的显示由当前会话与 tracking 状态驱动；退出须关闭本次输入输出和空间资源，
并按[存储契约](storage.md)结束并保存会话。
`AppState` 为练习／校准沉浸空间发放带代次的唯一所有权凭据；欣赏 Volume 不占用该空间。
入口在打开前保存自己的凭据，失败、取消、窗口消失及异步关闭只释放该凭据；
关闭完成前不允许新的所有者接管，旧窗口或旧回调不能关闭新空间。

曲库保留平面 Window，中央由 `LibraryStagePreview` 的 RealityView 呈现静态三维人物和钢琴，使用与欣赏共用的 `RecitalStaticStage` 资产加载入口。
预览随窗口布局等比适配，独立于所选曲目，不启动 `RecitalSession`、音频或动作运行时；曲库根视图由实际呈现状态统一决定三维舞台可见性：曲谱选择 Popover、文件导入、曲目删除确认、导入冲突与错误、练习记录重置确认、诊断概况／导出／清除及错误提示出现时隐藏实体，全部关闭后恢复同一舞台；不重复加载资产，关闭曲库时随视图释放。
曲目由原生曲谱选择 Popover 或上一首／下一首按钮选择，显式导入 MusicXML；删除非内置曲目须确认。右侧练习记录 Ornament 默认隐藏，由曲库内的练习记录按钮控制，不改变记录的存储与恢复。
底部在所选曲目旁提供「欣赏」，直接打开唯一原生 Recital Volume，不要求练习校准或启动 R2 会话。
通过同一个曲库解析器取得实际谱面，以 SHA-256 匹配演出归档；无匹配归档则仅呈现明确标注的静态人物和钢琴。
共同基准曲优先从 `R1Recitals.bundle/SeedScores` 进入曲库，曲库读取谱面，欣赏从同版原生演奏计划和统一音源生成音频。无同版动作时，音频与乐谱仍可独立验收；人物保持静态。
Volume 保持默认底部 Ornament，使用原生 SwiftUI 控件提供播放／暂停、重播、进度、乐谱、真实大小、琴键提示与实际比例。曲目只在曲库选择；欣赏固定正常速度，使用系统音量，不提供静音、音量、日夜切换或独立素材说明面板。不另开平面控制窗。展示设置只更新已有实体；提示读取同版物理击键区间，恢复原材质，不改动作、琴键几何或音频时钟。
隐藏原生 Volume 底板，保留系统窗口操作与 Ornament；不提供额外贴地或表面吸附。
曲库与 Volume 分别打开和关闭，不在两种窗口样式之间使用 pushWindow 继承姿态；Volume 使用重力对齐，关闭后重新打开曲库。
关闭欣赏回到曲库后再选择新曲，先释放旧音频，再装入新归档；取消代次阻止过时结果写回。返回或窗口消失时取消观察、排空资源交接并关闭音频图，
进入后台则暂停。每次窗口呈现另有身份，旧窗口的延迟退出不会清理重开的会话。

含空间资源的归档复用欣赏 Volume。归档加载者先核对 App 独立固定的人物导入合同，
`RecitalSpatialRuntime` 再检查合同内已知部件、完整骨架与形态映射、静止矩阵和琴键机构，
同一份加载期绑定直接交给姿态消费者，不保存全局网格内容缓存。
原生 System 每帧至多发起一个音频样本位置请求；写回前核对曲目与资源代次。
琴键、制音器、踏板与人物读取同一个音频位置。人物由唯一 v5 Track 采样完整局部 TRS 与逐 primitive 形态，
局部旋转 SLERP 后按同源关节姿态派生 CMC；离线验收和原生发布消费同一采样结果。
按显式骨架路径和源／原生通道映射写入；采样错误进入现有停止与错误反馈链，不能保留旧人物而继续推进琴键。
加载时停止导入动画，不选择 USD 的任意首条动画，也不另建时钟。
正式 Volume 只加载人物、钢琴和必要照明；原房间研究由 Feature 归档保留，不进入原生加载链。
每个异步加载阶段都检查取消、曲目身份与代次；失败或停止清理当次已加载引用。
依据实体可见包围盒及 RealityView 局部坐标对人物和钢琴统一居中、等比缩放；舞台保持固定初始朝向，按该朝向的实际包围盒确定尺寸；用户通过真实空间中的头部移动观察，模拟器验收通过 Roamer 改变头部位姿，不再提供 App 内的预设视角。真实大小使用原生动态窗口缩放及物理尺寸补偿，优先保持源资产米制比例；仅使用系统允许的窗口尺寸和已授予的绘制余量，无法容纳完整 1:1 模型时显示实际比例。展示变换只作用于共享舞台根实体，不改变物理求解坐标，也不套用浏览器相机。
切曲先释放旧实体，加载完成后再接入新实体；退出取消在途请求、移除 System 组件并释放模型和形态引用。
已有实际 Float 层级与 GPU 几何对照，完整双手演出、材质／法线表现、长期资源预算和真机体验仍未验收。
当前没有默认验收曲目；隔离静态人物或 SDK 动画探针不能作为正式演出。

当前示范双手和 AI 虚拟演奏者是两套独立的呈现：
前者按曲谱指法与接触计划渲染，后者按 AI 演奏 schedule 渲染角色和另一架琴。
不能把它们描述成已经统一的完整演奏者。
浏览器演奏及 TypeScript/Three.js 工具链已退役，历史研究保留在 Git 与 Feature 证据中。
独立开发工具归入 `Tools/`：[PerformanceExport](../Tools/PerformanceExport/README.md) 消费 Swift 核心生成演奏事实。
练习与欣赏共享 `PianoSamplerGraph`、YDP 音源和 MIDI 事件构造；`PianoOfflineRenderer` 通过 AVAudioEngine 手动渲染同一序列，欣赏播放器拥有临时 CAF 与实际样本时钟，关闭时释放。
`scripts/` 负责工程检查与测试启动；钢琴直接维护[正式资产](../Resources/Piano/README.md)，人物制作归入 [Tools/Performer](../Tools/Performer/README.md)，乐曲编辑及演奏导出归入 [Tools/PerformanceExport](../Tools/PerformanceExport/README.md)。
`Resources/Piano/` 和 `Resources/Performer/` 分别拥有模型及标定，`Resources/Music/` 按乐曲集中所有来源版本及辅助资料。App 仅打包所需 USDZ、许可明确的演奏归档、音源及 UI 资源；本地研究 MusicXML 仅 Debug 打包，源码和其他辅助资料不进入 App。
`Packages/RealityKitContent/` 只提供原生运行资源；离线转换及测试归 `Tools/Performer/native/` 和 `Tools/Performer/tests/`，独立手部和光照生成入口归 `Tools/`。
原生候选直接接入现有欣赏会话，正式演出仍遵守同版完整验收。
未来产品形态与阶段见 [Roadmap](roadmap.md)。

## R1 原生收敛方向

以下约束适用于后续实现，不表示现有演奏系统已经完成统一。
复用现有 SwiftPM 边界：谱面、音乐时序、离散指法和平台无关规则留在共享核心；
RealityKit 的 IK、骨骼、物理与资源对象由原生宿主持有；呈现消费唯一演奏事实和时钟。
Blender 及现有转换器继续负责资产制作，不为纯 Swift 重建成熟工具。

原生能力与现有自研算法用相同资产、输入和实际困难动作对照，先证明可达性、接触、连续性与成本，
再决定替代边界；文档存在或单个骨骼命中不证明框架能完成双手演奏。
正式核心算法保留一个所有者，已通过替代的旧实现和无消费者分支同步清理；
冻结的历史源码与失败证据可以保留，但不继续作为第二套运行时维护。
本地离线计算优先；纯值输入输出保持清楚即可，不为未来服务器预建网络协议、服务或兼容层。

## 跨模块契约

- 曲谱解释、演奏时钟、输入观察与渲染之间的数据方向见[数据流](data-flow.md)。
- 持久化、导入事务、恢复及隐私见[存储](storage.md)。
- 音乐生成和陪伴决策的后端契约及播放状态见[AI 陪伴](ai-companion-requirements.md)；
  新增研发优先级见 Roadmap。
- SDK、原生资源、工具链和权限见[配置](configuration.md)，验证见[测试](testing.md)。

具体文件、调用者和实现以 CodeGraph、源码及有效构建配置为准。
