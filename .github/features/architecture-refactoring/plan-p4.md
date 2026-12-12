# P4 · 音频资源所有权与功能化 App 目录

阶段结果：欣赏与现有业务共享音频资源时不发生所有权冲突；App 宿主按功能和平台职责组织，顶层四类横向目录全部退役。练习、录制和 AI 陪伴的业务实现原样保留，不在本阶段重新设计。

## 方案与依据

`Shared/Audio/PianoSamplerGraph.swift` 和 `PianoOfflineRenderer.swift` 已共用原生采样与离线渲染；`RecitalAudioPlayer.play` 与 `PracticeSequencerPlaybackService.PracticeAudioPlatformOperations.live` 分别设置进程级 AVAudioSession，音频识别亦有独立输入生命周期。会话属于进程而非音频图。为保证 R1 不被其他既有消费者抢占，必须收敛这一共享资源边界；不因此合并各播放器、重写 AI 或练习运行期。

AVP 目前按 Models、Services、ViewModels、Views 横向分目录，Library、Recital、Practice、Recording 等功能反复分布在四处；`LiveAppGraph`、`AppState` 与 Scene 入口也分散。Mac 宿主只有 App、欣赏视图和相机三个 Swift 文件，不需要四层目录。Xcode 使用 `PBXFileSystemSynchronizedRootGroup` 直接编译两个宿主及 Shared；同 target 内原样归位通常不需要改变类型或接口，但必须核对真实 build membership、路径消费者与资源。

<a id="p4-t1"></a>
### P4-T1 · 统一欣赏所需的音频资源所有权

承接原 R1 T6 的通用音频治理。以 `Shared/Audio/`、`RecitalAudioPlayer`、`PracticeSequencerPlaybackService`、`PracticeAudioRecognitionService`、`PracticeAudioRecognitionInputService`、AI 播放队列、录制/回放、`LiveAppGraph` 及 Mac 装配查清实际 AVAudioSession/engine 创建、category/mode/options、setActive、输入输出及 route/interruption/reset 的真实写入。

先复现既有音频告警与同一进程场景交接，分开系统音路、设备负载与 App 资源竞争；不能以重构后的单次正常播放证明破音已解决。结合 Apple Docs 核对 SDK 契约，在实际 App 装配点落实最小唯一进程音频会话 owner（不默认新增单例），统一必要的激活、用途交接、活跃消费者与结束；仅有真实用麦需求才采用录音类别，旧消费者不得停用新用途或其他活跃图。Mac 使用实际平台 API，不伪造 visionOS 专有会话。保留独立的欣赏样本时钟、练习 sequencer、AI 与录音播放机制；对后置业务只改必要资源调用，不重写调度、输入或后端选择。

欣赏离线合成与硬件输出保持分离，静止准备/seek 不创建输出图，暂停/曲终/退出释放输出图，恢复从最后呈现样本继续。移除已经替代的重复会话写入；保留实际持音、踏板、音源与诊断。不靠额外重试、固定延时或无条件重启掩盖冲突。

验收：稳定可复现的旧问题 Red→Green；完整覆盖欣赏播放、快速切换/重开、取消、中断、路由变化、前后台、复位、失败恢复及长时播放。核对欣赏与现有练习、麦克风、AI、录制回放等实际活跃消费者的互斥/交接，不改其业务语义；受影响路径按既有测试及实际输入回归，未受影响的后置功能不设新的交付门。主机与 Simulator 双路播放、HAL/RPC、起声/尾音、持音、实际同步及获授权真机分别取证；无法复现或归因的系统破音明确记录，不以 mock 或静音探针冒充音质验收。R1 保留完整演出的专业听评与音画验收。

<a id="p4-t3"></a>
### P4-T3 · 取消四类横向目录，按功能整理双端宿主

长期目录原则与边界见[架构](../../../docs/architecture.md#host-source-organization)。以下是结合现行源文件确认的迁移归属，不是要求预建空目录或 package。

| 目标功能目录 | 当前文件与来源 | 迁移边界 |
| --- | --- | --- |
| App | `Views/HappyPianistAVPApp.swift`、`ViewModels/LiveAppGraph.swift`、`ViewModels/AppState.swift`、`Models/WindowID.swift` | Scene、装配与确有跨功能的状态；不改业务状态机 |
| Library | 四类目录中的 Library，含 `SongLibraryViewModel`、`LibraryWindowView`、`LibraryStagePreview`、曲目与进度展示 | 曲库入口、呈现与必要业务接合集中；数据事务仍归共享 Library |
| Recital | `Views/Recital/*`、`ViewModels/Recital/RecitalSession+Library.swift` | AVP 专有 Volume、窗口交接及曲库接入；P3 已抽出的研究/共享实现不搬回宿主 |
| Practice | 四类目录中的 Practice，`ARGuideViewModel`、`PracticeSetupState*`、`Views/Shared/ImmersiveView.swift` 及实际练习呈现/交互 | 既有 Launch、Session、Input、Guides、Playback、AI 等真实子职责归位；保留类型、逻辑与接口，必要共享能力已经在 P2/P3/P4-T1 抽离 |
| PianoSetup | PianoChoose、PianoMode、Calibration 的现有选择、连接与校准文件，`PianoSetupCoordinator` | 按实际 Bluetooth、RealPiano、VirtualPiano 等子职责归位；校准与输入行为不变 |
| Tracking | ARSession、Tracking、HandInput、HandVisualization 的实际共享设备感知与输入 | 按实际调用者区分平台追踪、接触检测和仅练习呈现；不移动平台代码到纯算法包 |
| Recording | Recording 相关状态、`MIDIRecordingCoordinator`、录制界面、`RecordedTakeAligner` 等实际录制消费者 | 只做目录归位，不迁为独立业务 target 或改录音、对齐和存储语义 |
| Diagnostics | `DiagnosticsMenu`、`DiagnosticsArchiveDocument` 等宿主入口 | 诊断核心继续归现有 package |
| Infrastructure | 实际跨功能的 `AsyncStreamBroadcaster`、`CurrentValueAsyncStreamRelay`、`DebouncedActionScheduler` 等 | 只有多个真实消费者或明确平台职责才保留共用位置，不建新的万能 Common/Utils 桶 |

Mac 的 `HappyPianistMacApp.swift` 归 App，`MacRecitalView.swift` 与 `RecitalCamera.swift` 归 Recital；若实际只有少量文件，允许根目录平铺，不为了对称创建空结构。

先以 CodeGraph 确认 `Views/Shared`、`Models/Immersive`、`ViewModels` 根目录及其余混合归属文件的真实消费者。按功能小批原样移动同 target 源码；禁止改写后置业务的实现，也不要求移除名称含 Model、Service 或 ViewModel 的具体类型。功能内优先平铺，只有实际复杂职责才划分子目录，不能再复制 Models/Services/ViewModels/Views 四层树。保留确有用途的现有测试组织；仅同步失效路径和研究测试的实际目标归属。
同步 `HappyPianist.xcodeproj/project.pbxproj`、同步组及例外、实际 sources/build inputs、脚本、CodeGraph、文档与所有当前路径消费者；Resources/App 的资源装配与 Info.plist 不因新增 App 源码目录而重复打包。不为路径整理改 public API、生成第二份代码或保留旧路径链接。每批核对移动清单、源文件内容及实际编译闭包；纯迁移以文件字节或明确必要的引用修改证明行为不变，研究/算法迁移沿 P3 的验收独立核销。清空后删除四个横向根目录及其失效配置。

验收：两宿主实际构建及编译源集合无遗漏、重复或跨宿主引用，原生曲库→欣赏、静态与研究回放、窗口交接和资源释放实际通过。后置业务只验证路径/共同能力/音频交接所影响的真实入口，完整执行适用现有回归，不新增练习、录制、AI 功能或改其规则。根目录无四类横向分组，功能目录内不再机械复刻；符号、资源、设置、存储、后端选择与现有交互保持。以最终目录与源码同步架构页，不将文件夹冒充独立编译模块。

## 阶段验收

按 P1 基线与测试指南核对 R1 完整路径、共享音频、宿主实际编译/安装、移动文件身份及受影响的后置功能回归；逐项解释必要资源根因修复引起的可观察变化，不能靠删除失败断言或降低功能取得绿色。明确无法执行的真实条件及补验，不把后置业务内部重构列为当前阶段阻塞。阶段审计 Go 后进入 P5。
