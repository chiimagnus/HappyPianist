# P4 · 音频资源所有权与功能化 App 目录

阶段结果：欣赏音频资源所有权清楚，App 宿主按功能和平台职责组织，顶层四类横向目录全部退役。

## 方案与依据

`Shared/Audio/PianoSamplerGraph.swift` 和 `PianoOfflineRenderer.swift` 已共享采样与离线渲染；旧业务退役后，`RecitalAudioPlayer` 是当前 AVP 唯一音频会话写入者。无需为不存在的消费者另建协调器。唯一所有权按实际进程、会话与资源划分，不代表 Mac、Simulator 与真机共享一个音频对象；AVP 的平台会话策略与 Mac 的平台输出适配应保持各自契约，复用真正通用的采样、事件与播放能力。
AVP 仍有 Models、Services、ViewModels、Views 横向分组；Mac 宿主只有少量文件。Xcode 使用 `PBXFileSystemSynchronizedRootGroup` 编译宿主及 Shared；必须核对真实 build membership、路径消费者与资源。

<a id="p4-t1"></a>
### P4-T1 · 统一欣赏所需的音频资源所有权

承接原 R1 T6 的音频治理；P2、P3 阶段审计 Go 后进入本任务。`Shared/Recital/RecitalAudioPlayer.swift` 中的播放器 actor 已独占文件、输出图及样本时钟，`RecitalAudioExecutor` 隔离同步 AVAudio 文件、graph 和 RPC 工作；以该播放器、`Shared/Audio/` 及两端装配核对 AVAudioSession/engine 创建、激活、路由、中断及关闭的真实所有权。先验证已有正确实现，不重复搭建音频引擎、actor、协调器、时钟、消息总线或防御框架；仅对可定位根因与真正无用途的旧分支做最小修正。当前 `PianoSamplerGraph.live()` 无真实消费者，进入 P4 再次核对后删除该旧入口。
复现既有音频告警，区分系统音路、设备负载与 App 资源竞争；不能以一次正常播放证明破音解决。结合 Apple Docs 核对 SDK 契约；Mac 使用实际平台 API。离线合成与硬件输出分离；静止准备/seek 不创建输出图，暂停/曲终/退出按已确认的资源释放要求释放输出图，恢复从最后呈现样本继续。播放器负责真实呈现样本与硬件生命周期，会话负责用户播放意图、定位和代次；纯 ScorePerformance 调度、谱面、ECS、舞台均不另建播放时钟。释放/重建不能丢失实际演奏区间应恢复的持音、踏板或控制器状态，也不能重复发声或由旧异步回执复活已关闭的输出。按平台契约及同输入测量区分 App 资源泄漏、系统音路竞争与外部 Simulator 故障，不为无法归因的系统现象引入全局协调层。保留真实持音、踏板、音源、错误反馈与必要研发测量；不靠重试、固定延时或无条件重启掩盖问题。历史故障及证据限制见[音频回执](../r1-recital-performer/research/2026-12-11/audio-host-overload/receipt.json)与[P1 基线](research/p1-baseline/baseline.md)。
先按[引擎配置变化](https://developer.apple.com/documentation/foundation/nsnotification/name-swift.struct/avaudioengineconfigurationchange)与[`lastRenderTime`](https://developer.apple.com/documentation/avfaudio/avaudionode/lastrendertime)契约验证“系统先停 engine，再收到通知”：Mac 当前缺少配置变化处理，须覆盖输出采样率/声道变化导致的停图；样本时间不可用后不得退回旧调度起点，也不得把停止触发的完成回调误判为自然曲终。通知处理须核对当前图身份与代次，回到播放器执行器清理，不在引擎内部通知回调中同步销毁图。AVP 当前只有激活、无显式停用；停用策略及当前 SDK 的新失活/恢复建议通知须实际核验，[旧中断通知已废弃](https://developer.apple.com/documentation/avfaudio/avaudiosession/interruptionnotification)不等于当前通知失效，也不能据此宣称破音根因已定位或修复。

验收：稳定可复现问题 Red→Green；复用现有播放器/会话测试，先覆盖真实停图后的非零位置与持音/踏板恢复、停止回调与自然 EOF 区分、旧图迟到通知，再核销播放、快速切换/重开、取消、中断、路由变化、前后台、复位、失败恢复及长时播放。通知注入不能替代实际停图或硬件路由变化。主机与 Simulator 双路播放、HAL/RPC、起声/尾音、持音、实际同步及获授权真机分别取证；无法复现或归因的系统破音如实记录。R1 保留完整演出的专业听评及音画验收。

<a id="p4-t3"></a>
### P4-T3 · 取消四类横向目录，按功能整理双端宿主

长期目录原则与边界见[架构](../../../docs/architecture.md#host-source-organization)。以下是结合现行源文件确认的迁移归属，不是要求预建空目录或 package。

| 目标功能目录 | 当前文件与来源 | 迁移边界 |
| --- | --- | --- |
| App | `Views/HappyPianistAVPApp.swift`、`ViewModels/LiveAppGraph.swift`、`Models/WindowID.swift` | Scene、装配及 P3 已收敛的曲库欣赏请求与窗口协调；不改业务状态机 |
| Library | 四类目录中的 Library，含 `SongLibraryViewModel`、`LibraryWindowView`、`LibraryStagePreview`、曲目展示 | 曲库入口、呈现与必要业务接合集中；数据事务仍归共享 Library |
| Recital | `Views/Recital/*` | AVP 专有 Volume 与交互；请求和曲库解析由 App 的 `LiveAppGraph` 持有，P3 已删除 `RecitalSession+Library` 桥，不恢复旧路径 |

Mac 的 `HappyPianistMacApp.swift` 归 App，`MacRecitalView.swift` 与 `RecitalCamera.swift` 归 Recital；若实际只有少量文件，允许根目录平铺，不为了对称创建空结构。

先以 CodeGraph 确认 `Models`、`ViewModels` 根目录及其余实际文件的真实消费者。按功能小批原样移动同 target 源码；不要求移除名称含 Model、Service 或 ViewModel 的具体类型。功能内优先平铺，只有实际复杂职责才划分子目录，不能再复制 Models/Services/ViewModels/Views 四层树。保留确有用途的现有测试组织；仅同步失效路径和研究测试的实际目标归属。
同步 `HappyPianist.xcodeproj/project.pbxproj`、同步组及例外、实际 sources/build inputs、脚本、CodeGraph、文档与所有当前路径消费者；Resources/App 的资源装配与 Info.plist 不因新增 App 源码目录而重复打包。不为路径整理改 public API、生成第二份代码或保留旧路径链接。每批核对源文件内容、实际编译闭包与路径消费者；纯迁移以文件字节或明确必要的引用修改证明行为不变，研究/算法迁移沿 P3 的验收独立核销。同步删除已失效的原文件、配置、路径别名和无用途的目录，不等 P5；不额外维护一份长期移动清单。

验收：两宿主实际构建及编译源集合无遗漏、重复或跨宿主引用，原生曲库→欣赏、静态与研究回放、窗口交接和资源释放实际通过。同时验证旧入口、权限、源码与编译依赖均未恢复。根目录无四类横向分组，功能目录内不再机械复刻；符号、资源、设置、存储与现有欣赏交互保持。以最终目录与源码同步架构页，不将文件夹冒充独立编译模块。

## 阶段验收

继续核销[独立能力保全](../../../docs/architecture.md#independent-capability-contract)及其[验收要求](../../../docs/testing.md#independent-capability-acceptance)；本阶段职责分离不以转移或削减既有能力取得无依赖。

按 P1 基线与测试指南核对 R1 完整路径、共享音频、宿主实际编译/安装、移动文件身份及受影响的欣赏回归；逐项解释必要资源根因修复引起的可观察变化，不能靠删除失败断言或降低功能取得绿色。明确无法执行的真实条件及补验。阶段审计 Go 后进入 P5。
