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
                         音频 · 琴键 · 乐谱 · 人物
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

`RecitalArchiveLoader` 在准备播放时按实谱核对原文件中的[演奏计划](configuration.md#音乐与空间归档)。
直接验证其中已有的指法，不再重新挑选；仍核对实谱、物理键、键程和手指占用，并拒绝异版动作。
键盘几何由舞台独占。

钢琴试听与物理规划共用同键同 tick 的攻击分组，按最强来源只发声一次，各声部仍按各自时值在谱面亮起。
试听取同组最长音；编排时实体键表决定按松，显式手别或指法冲突时拒绝。踏板延响不等于继续按键。
钢琴裸谱试听和动作准备共用顺次复奏的松键时序；试听不要求能分配手指，明确标注其他乐器的谱仍沿用通用时序。
如果实际按键规划会改变试听 MIDI，动作准备会拒绝，试听仍可继续。明确选择的演奏版本仍使用自己的时钟与踏板。

`ScorePerformanceTimeSchedule` 从计划派生事件、停顿和边界，不保存独立秒表。离线渲染按已量化的 MIDI 顺序，把音符和踏板送入采样器自身的样本时钟，不能用 48 kHz 输出块决定先后。
播放使用生成的临时 CAF；演奏位置由源样本扣除输出时延得到，暂停、定位、研究范围及重播均使用它。

演奏文件的 `planJSON` 保留原样 UTF-8。v1 可带同版人物动作；v2 用 `joint-fingering-pedal-v2` 标记联合规划，不接受另写的踏板事件或人物动作。
[联评](configuration.md#音乐与空间归档)只在清晰的分解三和弦中寻找真实的声音接续。
同一书写声部相邻两音必须无书写休止，机械回程和下一击的准备时间都不缩短。
以执行该指法的同一只手判定攻击前后关系，不把另一手的同时起音当作中断。键中心横移只用于保守筛选，不证明人体可达。
本机采样音源和指法规划按同一[二值 CC64](https://midi.org/midi-1-0-control-change-messages)判断延音：64 至 127 开启，0 至 63 关闭。
谱内延音必须从前音松键之前持续到下一音起键之后，才可影响指法排序；不新增事件，也不改写谱内深度。
这是当前音源的开关行为，不是连续半踏模拟。

无谱踏板时，选中的同手同指连接才会生成踩抬。同一和声窗可以服务两手，只踩放一次，也允许整曲不踩。
原音符、力度与琴键起落不变，不用踏板遮掩早松。曲库冷读核对连接和指法身份，不重新选指。
预测与原谱踏板使用同一播放时钟；琴踏板回放不等于人物脚动作。

### 空间表现

琴键、踏板、制音器、乐谱及人物消费同一计划和时钟。光柱按物理击弦至开始松键呈现，不改写音乐。
舞台几何以米为单位，+Y 向上、+Z 朝演奏者。展示变换不改变物理输入；
同版动作只有经过验证的实际区间才驱动人物，区间外仍完整播放音乐、琴键和谱面。正式动作还须通过[演奏验收](testing.md#r1-quality)。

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

### 现有用户流程

macOS 和 visionOS 共用 SwiftUI 曲库视图。宿主持有窗口浏览状态；曲库预览不准备播放，也不更改演出会话。
点「欣赏」后才由宿主交接到舞台。visionOS 的 value WindowGroup 按请求 UUID 打开或关闭，
目标窗口 active 后交接，不用 pushWindow 继承不同窗口样式。操作见[曲谱资源库](configuration.md#曲谱资源库)。

欣赏采用单一原生玻璃 Ornament，使用系统底板、拖动条及表面吸附；真实大小优先 1:1，受系统限制时报告实际比例。
未吸附时以中央 C 键高度和底部绘制余量调整舞台；吸附后底面贴合。高度微调最多上下各 30 cm，受系统余量约束，
不读取现实地面绝对坐标或新增 ARKit 会话。

切曲复用舞台、清理旧帧及绑定，谱纸仅随书写谱面改变重建。实际播放时创建输出图，暂停、曲终、关闭释放；
播放中 seek 复用当前图。失活与音路变化后暂停，核对实际图及代次，等待用户恢复。每帧至多一个样本请求；
不在逐帧路径重建资源，不另建音乐时钟。过期加载、退出及回调不得接管新会话。

### 角色与演奏能力分离

人物是可替换资产，不是独立演奏引擎。共享算法消费真实骨架、关节域、蒙皮、坐姿、足底、指腹及琴键几何。
保留原人物比例，优先调整琴凳位置和高度；不改变琴键尺寸或键程迁就角色。

人物动作作者先选连续的腕掌路线，再在固定的掌坐标系内逐指拟合预备、按、持与松。
腕掌只解肩、肘、腕；指节只解自己的四个轴，相邻指只提供上一轮的让位信息。
掌面由实际覆盖的掌皮中层拟合，缺少掌皮的区域不参与估计。闲指的参考弧在这个中立掌面上测量，不随候选腕路重新定义。
掌路候选可以根据指端剩余的可达误差重选，但要比较原有持键支承；指节不直接改腕掌。
改指后接回原有动作与普通选路使用同一份原生端点和解码中点证据；接回时还会密查这条边。

Mac 与 visionOS 共用舞台加载；正式版本只读取包内舞台配置，不恢复旧人物选择。
Mac 的双手是同版林秋骨架的关节子集；骨架视图绘制同一关节姿态，不另起播放时钟或改变琴凳。
切换仅更换显示方式，不重新绑定曲目。随包 Demo 走同版演奏文件的正常校验，不写入最近曲库选择。
内部可显式替换构建配置并验证新舞台，不移交旧动作、实体或输出时钟。
入口及目录格式见[内部替换演奏人物](configuration.md#performer-import)。

更换物理输入须重新计算和验收受影响的指法、接触与动作；材质、照明及整体展示变换不改变音乐事实。
单手支承规划只读该手的机械事件和校准后的指距，沿原键程从后续按键的进入区倒推准备；没有共用引导区时先保留旧支承。
动作作者消费这条路线，不把它当触键证据；腕掌与手指候选仍共用原生键面、旧支承、速度和过渡检查。
如果两个支承引导区分离，而且按键窗口即使用腕速上限也不足以跨过去，选路先比较旧键支承，再比较总触键偏差与手型。
将来的音不能使原键提前失去支承。普通准备路径均不通、腕掌已停稳且当前只持原键时，可尝试保持原姿；真正的下压或复奏准备不走这条路。开始松键时仍须支承旧键，越过该边界后才让琴键自行回弹。
错过新键的下压窗口时，腕掌仍可沿引导区继续换位，在到达引导区时重新规划落位，不改键程、指法或发声时刻来掩盖迟到。
腕掌曲线向下一段传递姿态和出速；来势背离下一次下压时，可提前转向。普通路径不通时，持续持键可以沿已选腕掌路线延续指形；若整次下压在同一段内且本手没有其它承键职责，可沿真实键程带动原手型。带动原手型仍不通时，只在现有触键余量内沿键面法线另选完整下压轨迹。每条备选仍须验证实键支承、碰撞与编码内点。
本段旧支承可以释放时，候选按距下一次下压所剩的移动时间比较；短间隔的连续同键同指可共用回弹，
不因此搬手。如果同键换了手指，或该指中间弹了别键，按各次触键分别准备。
普通松键时，退指依据相邻闭合键体选择侧向或向上的避让，不要求手指继续按住回弹的键。
局部手指拟形不能回头改腕掌。动作包也不取代角色控制。
播放与生成不共享可变场景。会话负责取消当前动作任务，原生捕获后在主 Actor 外运行关节求解与几何审查。
运行时动作与曲目资源分离；本地求解和外部文件都走同版动作载入，校验通过后才原子更新本机文件，不写回曲库或 App bundle。
研究只用实际原生资产，不复制他人轨迹或预建多角色框架。

## 曲库存储与隐私

曲库以用户通过系统选择器授权的目录为唯一来源。App 只读目录内的原件，保存目录书签和本机偏好；
不把曲谱、演奏文件或动作另存到沙盒，也不读取或迁移旧导入索引。断开连接不修改原件。

- 扫描只索引授权目录内的支持文件。目录暂不可读时保留可重试的连接状态，不当作空曲库。
- 同一目录内，演奏版本按演奏计划记录的原始谱面 SHA-256 匹配 MusicXML/MXL；文件名不是身份。
  `ScorePreparationIdentity` 基于实际读取的谱面容器字节，变更后不能继续使用旧动作。
- 预览显示书写谱面与匹配当前谱面的演奏候选，不验证完整演奏。点「欣赏」后才加载所选版本并核对曲谱、演奏计划和实际舞台。
- 目录授权与偏好留在本机，不外传原件或目录信息。
