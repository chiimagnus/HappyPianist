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
| MusicXML | 类型化 MusicXML/MXL 文档、格式语义、源关联、结构及文件校验；仅依赖 ZIPFoundation，writer 属后续目标 |
| [MIDIFile](../Packages/MIDIFile/README.md) | 按整数 tick 读写 SMF 0/1/2，支持 PPQN 和 SMPTE 时基。读取保留原件字节，回放通过单一速度适配接口编码 |
| MusicCore | 格式中立的音乐事实、身份及通用规则 |
| MIDIIO | 独立实时 MIDI 端点及通信（CoreMIDI）；不链接当前欣赏 App |
| PianoNotation | 排版、字形及绘制；仅依赖 MusicCore |
| [MusicTranscription](../Packages/MusicTranscription/README.md) | 归并同一钢琴的 MIDI 事件，推断可审查的小节、节奏、谱表、声部与等音拼写。仅依赖 MIDIFile 和 MusicCore；不分配演奏手，不接入产品 |
| ScorePerformance | 中立演奏计划、物理事实、时序与一致性校验；依赖 MusicCore |
| PianoPerformance | 指法、机械时序、接触与连续动作求解；依赖 ScorePerformance、MusicCore 及必要数值工具 |
| ScorePreparation | 选谱、类型化格式映射、书写及中立演奏准备；仅依赖 MusicXML、MusicCore、ScorePerformance |
| Library | 曲库、文件事务与索引；仅消费 MusicXML 文件校验 |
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
静态看谱和文件导入不依赖专业求解器或音频设备。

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
具体语义范围和专业分页进度见[记谱引擎计划](../.github/features/piano-notation-engine/idea.md)。

### R1 欣赏归档与播放

`RecitalArchiveLoader` 在非主 Actor 校验同源[归档](configuration.md#音乐与空间归档)、键盘几何、规划配置及完整重建计划。
复用准备结果须核对当前输入和计划，不复用异版动作。

同键同 tick 的逻辑起音共享一次物理攻击，采用组内最大来源力度，保留各自身份、时值及所有者。
显式手别或指法冲突时拒绝。MIDI、接触及恢复消费唯一物理表；踏板延响不等于继续按键。

`ScorePerformanceTimeSchedule` 统一事件、停顿和边界。音频按同版计划离线生成临时 CAF，唯一运行时钟为实际源样本位置；
扣除输出时延得到演奏位置，暂停、seek、研究范围及重播均使用它。

### 空间表现

琴键、踏板、制音器、乐谱及人物消费同一计划和时钟。光柱按物理击弦至开始松键呈现，触点只显示真实研究数据；
二者不反向改写音乐。舞台几何以米为单位，+Y 向上、+Z 朝演奏者。展示变换不改变物理输入；
正式动作须与曲谱、计划、人物、钢琴及播放范围同版，并通过[演奏验收](testing.md#r1-quality)。

## 原生运行时与会话

| 所有者 | 状态与资源 |
| --- | --- |
| LiveAppGraph | AVP 欣赏请求、来源解析与窗口返回 |
| SongLibraryViewModel / Library | 选曲、导入交互及文件事务 |
| RecitalSession | 当前演出、加载、播放及取消范围 |
| RecitalArchiveLoader | 归档与独立可信舞台合同 |
| RecitalAudioPlayer | 临时 CAF、输出图、样本时钟及 AVP 音频会话 |
| RecitalSpatialRuntime | 同一舞台、机构及姿态发布 |
| HappyPianistMacApp / MacRecitalView | 内置曲目、Mac 窗口及相机 |

[Shared/PianoStage](../Shared/PianoStage/) 独占钢琴几何、绑定及机构，不处理曲目。
Shared/Recital 管会话、舞台、乐谱、动作和离线触点；Shared/Audio 管采样与音频 I/O。
原生研究生成与测量仅由 AVP Host 测试编译，实际捕获、绑定与采样等生产能力继续共享。

### 现有用户流程

曲谱资源窗口采用平面 SwiftUI，不加载 RealityKit 舞台或音频。点「欣赏」后才由宿主启动对应演出：
AVP 的 value WindowGroup 按请求 UUID 打开或关闭，目标窗口 active 后交接，不用 pushWindow 继承不同窗口样式。

欣赏采用单一原生玻璃 Ornament，使用系统底板、拖动条及表面吸附；真实大小优先 1:1，受系统限制时报告实际比例。
未吸附时以中央 C 键高度和底部绘制余量调整舞台；吸附后底面贴合。高度微调最多上下各 30 cm，受系统余量约束，
不读取现实地面绝对坐标或新增 ARKit 会话。

切曲复用舞台、清理旧帧及绑定，谱纸仅随书写谱面改变重建。实际播放时创建输出图，暂停、曲终、关闭释放；
播放中 seek 复用当前图。失活与音路变化后暂停，核对实际图及代次，等待用户恢复。每帧至多一个样本请求；
不在逐帧路径重建资源，不另建音乐时钟。过期加载、退出及回调不得接管新会话。

### 角色与演奏能力分离

人物是可替换资产，不是独立演奏引擎。共享算法消费真实骨架、关节域、蒙皮、坐姿、足底、指腹及琴键几何。
保留原人物比例，优先调整琴凳位置和高度；不改变琴键尺寸或键程迁就角色。

Mac 与 visionOS 共用人物导入、配置验证和舞台加载。预览模型可以只有静态姿态；用于演奏的目录另核对同版手部语义、
原生绑定与钢琴身份，模型修改由外部制作工具负责。新舞台加载成功后才结束旧会话并切换；坐姿未验证单独提示。
切换只向新会话移交当前已准备的谱面值；重新核对曲谱来源与演奏计划，按新舞台绑定琴键和播放，
不移交旧动作、实体或输出时钟。
导入只复制明确选择的人物文件到本 App 的 Application Support，不保存外部路径或授权，
也不写入曲库。实际操作及格式见[人物选择与导入](configuration.md#performer-import)。

更换物理输入须重新计算和验收受影响的指法、接触与动作；材质、照明及整体展示变换不改变音乐事实。
播放与生成不共享可变场景。会话负责取消当前动作任务，原生捕获后在主 Actor 外运行关节求解与几何审查。
运行时动作与曲目资源分离；本地求解和外部文件都走同版动作载入，校验通过后才原子更新本机文件，不写回曲库或 App bundle。
研究只用实际原生资产，不复制他人轨迹或预建多角色框架。

## 曲库存储与隐私

每个 App 只读写自己的 sandbox。曲库在 `Documents/SongLibrary/` 保存导入谱面、相对文件名、fingerprint、索引与事务；
已验证演奏版本按曲谱 ID、曲谱原始字节摘要及演奏归档摘要归属。曲谱换版不沿用旧归档。
显示偏好由 UserDefaults 持有。内置演出不自动入库；退役功能不删除既有用户数据。

- 导入验证授权文件，以同卷暂存、冲突确认和原子索引提交完成事务；不保存外部 URL、绝对路径或 security-scoped bookmark。
- 启动恢复由稳定曲库所有者协调，并发启动合并；恢复失败保留 journal、明确提示并允许重试，不把非空损坏存档覆盖为空库。
- 导入、删除与取消持有同一修改权；取消先等待当前事务结算，再清理剩余暂存及刷新索引。
- `ScorePreparationIdentity` 绑定 songID 与同次读取的原始 XML/MXL 容器字节 SHA-256，不伪造持久化曲库记录。
  运行期书写及演奏沿用同一来源。
- 不采集或导出诊断日志；事务只保留恢复事实，研究取证不外传未授权用户资料。
