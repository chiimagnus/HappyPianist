# P3 · 原生舞台、动作生成和欣赏运行时各归其主

阶段结果：两个 App 使用同一原生演出链，钢琴组件不依赖欣赏业务。研究和动作生成不属于正式播放器或某个 App 宿主，演奏算法与结果保持不变。

## 方案与依据

保留已完成的双端 Shared 源码迁移，不为跨端共享再建立平行 App 或重复 package。原生层只持有平台对象、可信绑定及呈现生命周期，P2 引擎只处理数值与计划。
按可独立验收的实际职责收敛目录：Shared 下区分 PianoStage（钢琴实体、机构、坐标及原生通用呈现）、Recital（欣赏归档、会话、控制和演出呈现）、Audio（现有采样与渲染，P4 收敛所有权）。保留两个 App 已有的 Shared 同目录直接编译方式及现有门禁，不为目录划分额外建 SPM 或 target。直接修正真实的反向符号引用：PianoStage 不消费 Recital 会话，Audio 不消费舞台。只有现有实际编译边界无法满足功能隔离时才按消费者证明最少所需的新 target。研究源使用现有 Host 测试 target 隔离，不另建研究 App。

<a id="p3-t1"></a>
### P3-T1 · 让钢琴与人物、欣赏独立装配

`Shared/Recital/Stage/GrandPiano.swift` 及 88 键、踏板、制音器机构是实际被双端欣赏使用的原生钢琴组件；`RecitalStageResources`、`RecitalStaticStage`、`RecitalNativeImportContract`、`RecitalSkinSurface` 按各自真实输入区分钢琴组件、人物资产绑定及演出舞台组合。
将共享钢琴及必要布局从 Recital 专有目录/接口拆到 Shared/PianoStage；保持琴键真实 geometry、米制坐标、键深与现有材质、静态模型以及真实三角琴比例。PianoStage 只拥有原生钢琴实体、机构及真实几何提取，不承担音乐事件调度、手部求解、人物绑定或欣赏归档校验；这些能力分别消费同一坐标合同，不因依赖独立而复制几何、键位或变换。光柱、触点诊断、乐谱纹理属于相应呈现，不污染键盘几何。人物绑定保持模型、标定、部件及原顶点身份，不在钢琴组件中依赖 Rain、曲谱或动作文件。
本任务以 P2-T4 在删除 Practice 前完成纯 Foundation 的 `RecitalStageConfiguration`、配置测试与实际消费者迁至 HappyPianistCore 的 `RecitalAssets` target 为前提；接续该合同处理原生钢琴、人物绑定和舞台装配，并复验 Shared、离线导出的直接消费与资产身份；不重建配置副本，不恢复 Practice 空 target 或转发层。人物、钢琴和音乐资源目录不按 App 复制；核对 `Tools/Build/install-recital-stage.py` 与 music installer 的输入输出。`LiveAppGraph` 读取 `R1Recitals.bundle/SeedScores` 与 App 资源根 `SeedScores`，前者是正式归档曲目、后者包含 Debug 未归档曲目，不是可机械删除的旧版本 fallback；保留实际两类资源用途与 Release 排除研究资产的边界。每次资源/源码归位同时更新实际 installer、测试与路径引用，删除被替代入口。

验收：当前 Rain 与琴的模型、资产/许可、标定和实际舞台身份不变；88 键/黑白键、踏板、制音器、琴键复位、共享光柱/触点、曲库→欣赏交接均使用同一原生组件，无第二架琴或重复实体所有者。原生静态、实验动作、模型错配/缺失、Release 排除研究资产等专项及两端构建通过；独立资产配置由实际离线工具消费，不引用 UI 或 Practice。

<a id="p3-t2"></a>
### P3-T2 · 让人物生成与研究验证脱离正式播放

核对 `HappyPianistAVP/Services/Recital/` 的四份文件：`RecitalNativeMotionGeneration`、`RecitalNativeHandRig`、`RecitalPianoContactSurface`、`RecitalSkinSurface+Measurement`，沿 CodeGraph 区分真实运行消费者和 Host 研究/导出测试。原生导入/骨骼与蒙皮捕获属于真实 SDK adapter；P2 数值求解器是共享算法，不拥有 RealityKit Entity。
实际源码引用中，`RecitalNativeMotionGeneration`、`RecitalNativeHandRig` 与 `RecitalPianoContactSurface` 的消费集中在 AVP 研究源及 `HappyPianistAVPTests/Recital` 的生成、手骨架、键面和触点导出测试。将研究专属实现与 `RecitalSkinSurface+Measurement` 中研究专属测量直接归入现有 `HappyPianistAVPTests/Recital` 编译成员，复用既有 Host/testable 入口与 Tools 启动脚本；不另建源路径桥接、工具 App 或研究运行时。原 `Shared/Recital/Stage/RecitalSkinSurface` 被 `RecitalNativeImportContract`、`RecitalSpatialArchive`、`RecitalTouchTrack` 实际消费，必须保留相应运行能力。在生产链确有需要的绑定、姿态发布、真实蒙皮导入校验继续归共享原生资产/动作适配，不整文件机械搬进测试。正式运行可消费完整经过验证的动作，但 Release 编译源与依赖中不得带入研究生成及探针；Debug 保留现有真实研究动作选择和读取。
将 `Shared/Recital/Motion/` 中既有动作合同、采样、校验、`RecitalPerformerPose` 的姿态应用与仅研究的导出测量分界；同一个可信动作/原生绑定接口，不重写插值、归档格式、骨架或物理算法。研究工具消费正式引擎和实际原生绑定，拥有研究输入、实验编排及测量，不接管共享算法；正式运行只消费已有同版动作及必要绑定，不把研究代码改名为生产 helper，也不把生产必需的绑定迁出后复制回运行时。
R1 T22 的 paused-candidate 与原始 Red/冻结源码不修改；同步新路径、调用方、测试 target 与启动脚本的迁移说明，保留原回执。不得先应用候选以证明重构，亦不启动新一轮研究。

验收：原生 HandRig、ContactSurface、SkinSurface、NativeImportContract、MotionBinding、TouchExport、NativeMotionGeneration 等现有适用验证正常在新归属中执行；相同冻结样本的绑定、原生骨态、源材料、几何/数值与失败语义等价。仅必要的重构回归使用已有样本，不启动 T22 新探索。实际 Release 源成员/链接及资产包检查无研究生成和未授权产物；Debug 仍可合法选择和播放现有实验动作；不将原生静态通过冒充动态质量通过。

<a id="p3-t3"></a>
### P3-T3 · 收敛双端欣赏会话与平台宿主边界

沿 `Shared/Recital/RecitalArchive.swift`、`RecitalSession.swift`、`RecitalAudioPlayer.swift`、`RecitalSpatialRuntime.swift`、`RecitalPlaybackViews.swift`、`MacRecitalView`、`RecitalWindowView` 与 `LiveAppGraph` 的实际流向。把共同归档、已准备演奏/谱面、动作读取、播放状态与采样时钟、ECS 呈现分别交给现有明确 owner，移除 P2 后已无用途的 Practice 依赖与跨层 helper。`RecitalSession.LibraryRequest`、`requestLibrarySong`、`loadSong`、`closeLibraryWindow` 与窗口标识是当前 AVP 专有接入点；将专有请求/窗口协调归现有 AVP Library/Recital 装配，Mac 窗口/相机留自身宿主。共享会话只接受实际选择、播放与舞台交接意图，不为导航另建协调器、协议层或平行会话，也不把 AVP 状态随文件移动到另一共享目录。保留一座共享舞台和每次演出的唯一时钟，实际音频所有权 P4 实施。每个宿主的真实演出由自身会话持有一次演出身份、用户播放意图及取消范围，舞台 runtime 独占实际实体与呈现资源，音频 player 独占输出图及实际样本时间；UI 与 ECS 只读取/投影同次演出状态，不另行积分计时或拥有第二份可写播放状态。曲库预览与欣赏窗口交接同一实际舞台，不因 View 生命周期、切曲或相机切换重建资产；最终关闭才释放，异步完成必须匹配所属会话及请求代次。Mac、AVP 是独立进程，不以跨进程全局单例统一时钟或资源。现有 UI 周期观测与 ECS `spatialSnapshot` 若均读取实际音频时钟，不是双时钟；不为统一回调另建定时器或观察框架。删除迁移后仅服务旧请求/旧页面的状态、重复判断与 helper；实际不同异步边界的代次、取消和舞台 owner 判定仍保留。P3 不提前更改 P4 的音路策略。
核对 Xcode 同步组、sources membership、各 target 的 package product 依赖、installer 及测试入口；两个宿主平等消费共享源码，不再手动跨宿主挑选文件。确需跨端复用的呈现层可共用原生 API 或窄平台差异，ARKit/ImmersiveSpace、Volume Ornament、Mac 相机等明确平台能力不强行泛化。

验收：macOS 与 visionOS 27.2 的原有欣赏行为不变，实际选择曲目、静态预览、实验动作、光柱/触点开关、声音、暂停、定位、重播、曲终、切曲、关闭及恢复；曲库无匹配归档时仍明确静态预览，旧异步任务不能复活舞台；同一模型、时钟、纹理和资源正常交接/释放。两个 App 的 Debug/Release 构建与现有 Host/原生交互通过，不要求 R1 新整曲动作或新谱架分页。更新实际架构页与依赖检查。

## 阶段验收

继续核销[独立能力保全](../../../docs/architecture.md#independent-capability-contract)及其[验收要求](../../../docs/testing.md#independent-capability-acceptance)；本阶段职责分离不以转移或削减既有能力取得无依赖。

按 P1 冻结配置和当前真实可用输入验证两个 App、共享钢琴、研究与正式编译边界、安装与归档身份、合法 Debug/Release 内容、实际原生画面与资源生命周期。跑现有 installers 正反例和 dependency checker，验证 Mac 不依赖 AVP、研究测试不泄漏到正式宿主。所有适用异常、错配、取消、重复进出、视角/显示设置与设备差异记录；只有实际测试证明的范围核销，R1 未通过的专业动作质量保留原状态。阶段审计 Go 后进入 P4。
