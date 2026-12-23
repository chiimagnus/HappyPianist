# 架构与数据契约

正式产品是原生 visionOS App，Mac 为开发欣赏入口。

<a id="target-architecture"></a>
## 模块与依赖

```text
平台宿主         HappyPianistAVP · HappyPianistMac
共享原生运行时   Shared：PianoStage · Recital · Audio
产品业务         HappyPianistCore：Library · ScorePreparation · RecitalAssets
专业能力         PianoNotation · ScorePerformance · PianoPerformance
                MusicTranscription
音乐基础         MusicXML · MIDIFile · MusicCore · MIDIIO
```

这是职责分层，不是完整编译依赖图；消费者直接使用所需模块。

<a id="target-package-boundaries"></a>
### 模块职责

| 模块 | 职责与依赖 |
| --- | --- |
| MusicXML | 类型化 MusicXML/MXL 读取、校验及原样 XML 的 MXL 封装；仅依赖 ZIPFoundation，不将类型化模型重写为 XML |
| [MIDIFile](../Packages/MIDIFile/README.md) | 按整数 tick 读写 SMF 0/1/2，支持 PPQN 和 SMPTE 时基。读取保留原件字节，回放通过单一速度适配接口编码 |
| MusicCore | 格式中立的音乐事实、身份及通用规则 |
| MIDIIO | 独立实时 MIDI 端点及通信（CoreMIDI）；不链接当前欣赏 App |
| PianoNotation | 排版、字形及绘制；仅依赖 MusicCore |
| [MusicTranscription](../Packages/MusicTranscription/README.md) | 归并同一钢琴的 MIDI 事件，推断可审查的小节、节奏、谱表、声部与等音拼写。仅依赖 MIDIFile 和 MusicCore；不分配演奏手，不接入产品 |
| ScorePerformance | 中立演奏计划、物理事实、时序与一致性校验；依赖 MusicCore |
| PianoPerformance | 指法、机械时序、接触与连续动作求解；依赖 ScorePerformance、MusicCore 及必要数值工具 |
| ScorePreparation | 选谱、类型化格式映射、书写及中立演奏准备；仅依赖 MusicXML、MusicCore、ScorePerformance |
| Library | 曲库目录授权、只读扫描与曲目解析 |
| RecitalAssets | 资产配置、文件身份与研究资产校验；仅依赖 Foundation |
| Shared | 两端共享的原生舞台、回放及音频资源 |
| HappyPianistAVP / HappyPianistMac | 各自的窗口、交互及装配 |
| RealityKitContent | 独立手部素材导入验证；仅测试目标依赖 |

ScorePerformance 与 PianoPerformance 属于同一 [PianoPerformance package](../Packages/PianoPerformance/README.md)
的单向 target，私有数值依赖 CPianoContactQP 仅属于后者。具体包的公开用法见各自 README。

<a id="independent-capability-contract"></a>
### 独立能力保全

格式规则只由对应 SDK 解释，产品映射不得重新解析原始属性；保留原有合法非钢琴能力。
移除产品代码后，MusicXML 仍提供既有类型化能力，ScorePerformance 仍能独立保存计划及调度，PianoStage 仍能驱动真实钢琴。
静态看谱和曲库扫描不依赖专业求解器或音频设备。

每个事实、可写状态和资源有唯一所有者；禁止隐式重新导出、循环依赖及测试依赖泄漏。
以真实消费者和[独立能力验收](testing.md#independent-capability-acceptance)证明边界，不以拆包或无环图代替行为。
通过现有装配点注入依赖；只有实际替换或隔离需求才增加协议、工厂或全局资源。

<a id="host-source-organization"></a>
### App 源码组织

AVP 按 App、Library、Recital 三个功能组织；Mac 独立维护其入口。两端直接编译 Shared，不引用彼此宿主源码。
资源与 Info.plist 独立装配。不建立横向 Models、Services、ViewModels、Views 分组或无实际职责的抽象层。

<a id="target-music-flow"></a>
## 音乐数据流

```text
MusicXML/MXL → MusicXML → ScorePreparation → MusicCore 书写事实 → PianoNotation
                                  │
                                  ↓
                         ScorePerformancePlan → PianoPerformance（按需规划）
                                  │
                         音频 · 琴键 · 谱面高亮 · 模型姿态
```

当前曲库仅接受 MusicXML/MXL。独立 [MIDIFile](../Packages/MIDIFile/README.md) 读取尚未接入曲库。
后续 MIDI 记谱由 MusicTranscription 产生中立书写事实。

### 曲谱与参考演奏

源谱保留 part、staff、voice、原始时值及元素顺序；反复后的 occurrence 不替代原书写身份。
同 tick 的不同小节、作用域及端点保留实际来源；属性进入、退出及恢复由真实结构决定。
非共同小节边界沿 typed 小节打印布局传递；排版从实际来源派生共同书写段，保留各 Part 的原 tick 和零时长小节顺序。
准备使用 3840 ticks/quarter，不能精确推断的书写时值保留诊断。

ScorePreparation 显式选择逻辑乐器并建立 `ScoreNotationProjection`；静态谱面不要求可播放音符。
演奏关联只接受同一来源与中立事实，专业规划可更新计划身份和物理结果，不改写原谱明确手别、指法或逻辑音符。

书写可见性、颜色、样式与发声独立。隐藏符号或缩写不改变逻辑事件，纯参考声明、cue 及仅供显示的附加谱表不额外发声。
布局、滚动与纸面共用实际墨迹、字形尺寸、默认值及全局 tenths；固定谱首与正文分别裁切。
谱架上的实体纸页若没有源谱页尺寸，按实际纸宽换算 1.75 毫米的默认谱线间距；有源谱页尺寸时仍使用原谱比例。
静态几何在主 Actor 外一次准备，播放仅动态投影锚点、属性及高亮。
专业记谱的原谱与渲染对照见[验证与测试](testing.md#notation-engine-acceptance)。

### R1 欣赏归档与播放

`RecitalArchiveLoader` 在准备播放时按实谱核对 `.hpperformance` 内的演奏计划。
直接验证其中已有的指法，不再重新挑选；仍核对实谱、物理键、键程和手指占用，并拒绝异版动作。
「按谱播放」使用原谱的音符、速度、停顿和踏板，不预测指法或踏板；琴键按实际 MIDI 按住区间联动，不合成动作。

钢琴试听与物理规划共用同键同 tick 的攻击分组，按最强来源只发声一次，各声部仍按各自时值在谱面亮起。
试听取同组最长音；编排时实体键表决定按松，显式手别或指法冲突时拒绝。踏板延响不等于继续按键。
钢琴裸谱试听和动作准备共用顺次复奏的松键时序；试听不要求能分配手指，明确标注其他乐器的谱仍沿用通用时序。
如果实际按键规划会改变试听 MIDI，动作准备会拒绝，试听仍可继续。明确选择的演奏版本仍使用自己的时钟与踏板。

`ScorePerformanceTimeSchedule` 从计划派生事件、停顿和边界，不保存独立秒表。离线渲染按已量化的 MIDI 顺序，把音符和踏板送入采样器自身的样本时钟，不能用 48 kHz 输出块决定先后。
双端用 `AVAudioUnitSampler` 和原生峰值限制器生成临时 48 kHz 立体声 CAF。
演奏位置由源样本扣除输出时延得到，暂停、定位、动作采样及重播共用它。

演奏文件的 `planJSON` 保留原样 UTF-8。v1 可带同版人物动作；v2 用 `joint-fingering-pedal-v2` 标记联合规划，不接受另写的踏板事件或人物动作。
联评只在清晰的分解三和弦中寻找真实的声音接续；只换指法不改变声音。
同一书写声部相邻两音必须无书写休止，机械回程和下一击的准备时间都不缩短。
以执行该指法的同一只手判定攻击前后关系，不把另一手的同时起音当作中断。键中心横移只用于保守筛选，不证明人体可达。
本机采样音源和指法规划按同一[二值 CC64](https://midi.org/midi-1-0-control-change-messages)判断延音：64 至 127 开启，0 至 63 关闭。
谱内延音必须从前音松键之前持续到下一音起键之后，才可影响指法排序；不新增事件，也不改写谱内深度。
这是当前音源的开关行为，不是连续半踏模拟。

无谱踏板时，选中的同手同指连接才会生成踩抬。同一和声窗可以服务两手，只踩放一次，也允许整曲不踩。
原音符、力度与琴键起落不变，不用踏板遮掩早松。曲库冷读核对连接和指法身份，不重新选指。
预测与原谱踏板使用同一播放时钟；琴踏板回放不等于人物脚动作。

### 空间表现

琴键、踏板、制音器、乐谱及模型消费同一计划和时钟。光柱按击弦至开始松键的区间呈现，不改写音乐。
接触是对动作的独立观察，不回写曲谱、键程、踏板或声音。亮键、键位下沉和音符发声都不证明模型触到了键。
舞台独占键盘几何；规划、回放和谱架使用同一版。坐标单位为米，+Y 向上、+Z 朝演奏者。
谱架从当前 MusicXML 生成开篇最多两页的原生谱纸纹理，不随包提供 PDF 或 PNG。

空间由原生 Scene 和 RealityKit 的实体、组件及系统管理，不另建场景图或帧循环。
根据任务选择 Window、Volume 或 ImmersiveSpace，维持稳定 Scene ID；`pushWindow` 只用于单层前进与返回。
常用控制沿用系统 toolbar、ornament、glass 和 hover；不把窗口初始位置当成持续贴附约束。
空间手势使用实体目标与必要的 collision／input component，按实际空间变换 points、metres 和实体坐标，不从固定屏幕或 gaze 坐标猜位置。
`RealityView.update` 同步已有状态；按场景生命周期加载资源，逐帧只推进实际时钟和状态。

<a id="native-motion-contract"></a>
### 舞台与动作合同

物理身份包含原生模型、标定、绑定、座位与同版钢琴几何。更改物理输入后按新舞台生成并验收动作，不改哈希冒充同版；
材质、照明及整体展示变换不改变音乐事实。计划的键盘身份与舞台不符时拒绝播放该计划。

| 动作来源 | 播放契约 |
| --- | --- |
| 曲库演奏文件 | 可嵌入 `research-local-trs/v2`，保存来源与实际区间。只在同谱、同计划和同物理舞台驱动姿态；区间外音乐、琴键和谱面继续。 |
| 内部完整演奏验收 | 文档版本 7、`complete-local-trs/v1` 保存全部关节局部 TRS 和逐 primitive 形态权重。要求 `stagePhysicalIdentity`、实际计划摘要与资产匹配，从 0 覆盖全曲，并核对四个机械事件边界的接触。缺帧、未解决的质量问题或研究片段不能充当正式动作。 |

空间描述 schema 3 记录关节层级、源 primitive、原生 modelID／partID、网格计数、形态通道及适用手别。
空间描述、几何及原生导入合同各限 1 MiB；人物、钢琴 USDZ 各限 256 MiB；动作 JSON 限 64 MiB。
完整与研究动作共用 `anatomical-parent-offset/slerp-anatomical-local-rotation/linear-morph`：
先验证端点，旋转用 SLERP，形态权重线性插值；只重建合同允许的解剖父级补偿平移，其余平移和缩放固定。

可信的 `RecitalNativeImportContract` 随舞台装入 `R1Stage.bundle/Contracts/`，其摘要由舞台配置固定，不从曲目归档取信任。
准备姿态发布时，合同核对实际模型及部件、拓扑、材质、静止关节、形态、模型相对根的变换和同次捕获的原序蒙皮槽与逆绑定。
映射只准备一次，逐帧不重读网格。更改资产、转换器或验证 SDK 后重做[绑定捕获](../Tools/Performer/README.md#原生导入绑定)
和[原生验证](testing.md#原生绑定与入场)。导入通过不等于[演出通过](testing.md#r1-quality)。

普通 App 不加载历史冻结目录；仅 Debug 测试宿主可显式用它们[复现实验](../Tools/Testing/native-motion-research.md)。

## 原生运行时与会话

| 所有者 | 状态与资源 |
| --- | --- |
| LiveAppGraph | visionOS 曲库窗口选曲、演出请求和窗口交接 |
| SongLibraryViewModel / Library | 目录连接与扫描状态、曲目及版本索引 |
| RecitalSession | 当前演出、加载、播放及取消范围 |
| RecitalArchiveLoader | 归档与独立可信舞台合同 |
| RecitalAudioPlayer | 临时 CAF、输出图、样本时钟及 AVP 音频会话 |
| RecitalSpatialRuntime | 同一舞台、机构及姿态发布 |
| HappyPianistMacApp / MacRecitalView | Mac 曲库窗口选曲、舞台操作及相机 |

[Shared/PianoStage](../Shared/PianoStage/) 独占钢琴几何、绑定及机构，不处理曲目。
Shared/Recital 管会话、舞台、乐谱和动作；Shared/Audio 管采样与音频 I/O。
Mac 宿主使用共享原生引擎做生成和几何取证；visionOS 宿主另有专用研究探针。普通播放不运行这些测试。

新 SwiftUI 状态优先 Observation。使用系统语义控件并保留身份、焦点、输入和无障碍；确有平台缺口时才自定义呈现。
不以强制刷新、重复挂载、固定延迟或无界缓存处理性能或状态问题。
解析、阻塞 I/O 和求解在主 Actor 外执行，只跨隔离边界传必要的 Sendable 值；
不用 `@unchecked Sendable`、`nonisolated(unsafe)` 或延迟派发掩盖竞态。
错误、恢复、设置和研发诊断归实际拥有者，不另设产品持久化、诊断日志或导出子系统。

### 现有用户流程

macOS 和 visionOS 共用 SwiftUI 曲库视图。宿主持有窗口浏览状态；预览曲谱不准备播放。
Mac 曲库按动作声明的物理配置身份筛选版本，包含模型、标定和舞台基准，不以标题或文件名匹配。
筛选不修改原谱或计划，也不替代播放前的完整验证。
点「欣赏」后才由宿主交接到舞台。visionOS 的 value WindowGroup 按请求 UUID 打开或关闭，
目标窗口 active 后交接，不用 pushWindow 继承不同窗口样式。操作见[曲谱资源库](recital.md#曲谱资源库)。

欣赏采用单一原生玻璃 Ornament，使用系统底板、拖动条及表面吸附；真实大小优先 1:1，受系统限制时报告实际比例。
未吸附时以中央 C 键高度和底部绘制余量调整舞台；吸附后底面贴合。高度微调最多上下各 30 cm，受系统余量约束，
不读取现实地面绝对坐标或新增 ARKit 会话。

切曲复用舞台、清理旧帧及绑定，谱纸仅随书写谱面改变重建。实际播放时创建输出图，暂停、曲终、关闭释放；
播放中 seek 复用当前图。失活与音路变化后暂停，核对实际图及代次，等待用户恢复。每帧至多一个样本请求；
不在逐帧路径重建资源，不另建音乐时钟。过期加载、退出及回调不得接管新会话。

### 角色与演奏能力分离

完整人物和局部模型使用同一种[舞台配置](configuration.md#舞台与模型)。林秋双手已有独立资产与绑定，无需先解全身或从全身轨迹裁取。
模型尺寸、键形与键程是求解输入，不靠展示缩放来弥补触键。切换模型保留曲目、版本和时钟，只重绑匹配的动作。

#### 演奏系统契约

| 职责 | 输入与输出 |
| --- | --- |
| 音乐规划 | 从曲谱确定指法、键与踏板事件；不写模型姿态。需要变更指法时产出明示的演奏版本，不隐改原计划。 |
| 腕臂与手掌 | 用当前支承、下一击和模型可达域提出连续掌路；不凭曲名决定运动。 |
| 逐指动作 | 在掌路上解准备、下压、持键和松手，返回可达性与接触证据；不直接回写腕掌。 |
| 双手协调 | 处理共享键面、避让和轨迹衔接；通过可达性反馈要求重新求解，不接管单指关节求解。 |
| 键与踏板机构 | 从计划回放，不依赖演奏模型。脚部只从踏板深度与足部标定生成姿态；没有足部能力也不影响琴踏板或声音。 |
| 发布与验收 | 只发布同版动作；在解码后的真实模型上独立观察接触和连续性，不把求解目标、残差或亮键当作证据。 |

旧键在回程起点仍是满键深，腕掌与逐指都须保留支承，不能为下一击提前放开。
从该时刻之后才允许离键；近距同指复奏也可贴键跟随回程，键须先回到可再次击发的位置。
如果没有满足持键、键面和速度约束的候选，应回到相应的掌路、逐指或指法职责求解，而不是给不可行动作重新排分。
回读发现误差时修正负责该误差的表示或生成逻辑，不在播放端补姿态。

#### 当前实现

现有腕掌、逐指与双手选路已部分分离，但[共同作者](../Shared/Recital/Motion/RecitalEventMotion.swift)仍同时承载手部模型、事件目标和选路。
整曲预览绕过严格边验证，严格研究则可拒绝不可行边；两者都不能靠选路给缺失的候选补出可行轨迹。
孤立单音的普通及既有承键路线失败后，可按真实键深联接已准备的起压与击底手形。严格生成可先沿键程试出击底，
但不发布内部搜索姿态。若编码的弦段比实际键程先下沉，可用原键深减掉超前部分后重验。起末、音钟和对侧路径不改，
双手端点与实际回读中点仍须通过。
上表是重构约束，不代表整曲生成已经满足它。合格与否看[双手整曲验收](testing.md#whole-motion-preview)。

生成和播放不共享可变场景。原生捕获后，求解和几何审查离开主 Actor；会话拥有取消权限。
研究输出和运行时加载不写回曲库或 App 包。

## 曲库存储与隐私

曲库以用户通过系统选择器授权的目录为唯一来源。App 只读目录内的原件，保存目录书签和本机偏好；
不把曲谱、演奏文件或动作另存到沙盒，也不读取或迁移旧导入索引。断开连接不修改原件。

- 扫描只索引授权目录内的支持文件。目录暂不可读时保留可重试的连接状态，不当作空曲库。
- 同一目录内，演奏版本按演奏计划记录的原始谱面 SHA-256 匹配 MusicXML/MXL；文件名不是身份。
  `ScorePreparationIdentity` 基于实际读取的谱面容器字节，变更后不能继续使用旧动作。
- 目录授权与偏好留在本机，不外传原件或目录信息。
