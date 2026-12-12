# P3 · 原生舞台、动作生成和欣赏运行时各归其主

阶段结果：两个 App 使用同一原生演出链，钢琴组件不依赖欣赏业务；保留现有虚拟练习对同一三角琴的消费，不重新设计练习。研究和动作生成不属于正式播放器或某个 App 宿主，演奏算法与结果保持不变。

## 方案与依据

保留已完成的双端 Shared 源码迁移，不为跨端共享再建立平行 App 或重复 package。原生层只持有平台对象、可信绑定及呈现生命周期，P2 引擎只处理数值与计划。
按可独立验收的实际职责收敛目录：Shared 下区分 PianoStage（钢琴实体、机构、坐标及原生通用呈现）、Recital（欣赏归档、会话、控制和演出呈现）、Audio（现有采样与渲染，P4 收敛所有权）。从实际引用决定是否需将共享原生层改为独立 target；已有两个 App 同目录直接编译且有门禁，单纯改为 SPM 无可验证收益则保留。若保留共享直接编译，以实际符号调用关系、源码归属及负例检查保证 PianoStage 不反向依赖 Recital/练习会话、Audio 不依赖舞台，不能冒充已建立独立编译 target；若存在真实跨层耦合且编译边界可以消除，则在相应任务内建立最少所需的共享 target 并迁移真实消费者。研究工具必须拥有可验证的独立编译归属，不可仅改目录名。

<a id="p3-t1"></a>
### P3-T1 · 让钢琴与人物、欣赏与练习独立装配

`Shared/Recital/Stage/GrandPiano.swift` 及 88 键、踏板、制音器机构是实际被欣赏、虚拟练习共同使用的原生钢琴组件；`RecitalStageResources`、`RecitalStaticStage`、`RecitalNativeImportContract`、`RecitalSkinSurface` 按各自真实输入区分钢琴组件、人物资产绑定及演出舞台组合。
将共享钢琴及必要布局从 Recital 专有目录/接口拆到 Shared/PianoStage；保持琴键真实 geometry、米制坐标、键深与现有材质、静态模型以及真实三角琴比例。光柱、触点诊断、乐谱纹理属于相应呈现，不污染键盘几何与练习输入。人物绑定保持模型、标定、部件及原顶点身份，不在钢琴组件中依赖 Rain、曲谱或动作文件。
`RecitalStageConfiguration` 目前在 Practice，亦由 `Tools/PerformanceExport/StageSelection.swift` 使用。将这类共用不可变资产合同迁至 HappyPianistCore 中独立的资产配置 target（建议 RecitalAssets，仅承载实际合同，不引入渲染或练习）；离线导出与 Shared 的实际调用方直接消费。人物、钢琴和音乐资源目录不按 App 复制；核对 `Tools/Build/install-recital-stage.py` 与 music installer 的输入输出。
保留 `VirtualPianoInputController`、真实键盘标定和 ARKit 追踪在 AVP 平台；真实钢琴和虚拟钢琴仍共用必要坐标契约，不以结构整理改交互。

验收：当前 Rain 与琴的模型、资产/许可、标定和实际舞台身份不变；88 键/黑白键、踏板、制音器、琴键复位、共享光柱/触点、曲库→欣赏交接及虚拟练习均使用同一原生组件，无第二架琴或重复实体所有者。原生静态、实验动作、模型错配/缺失、Release 排除研究资产等专项及两端构建通过；独立资产配置由实际离线工具消费，不引用 UI 或 Practice。

<a id="p3-t2"></a>
### P3-T2 · 让人物生成与研究验证脱离正式播放

核对 `HappyPianistAVP/Services/Recital/` 的四份文件：`RecitalNativeMotionGeneration`、`RecitalNativeHandRig`、`RecitalPianoContactSurface`、`RecitalSkinSurface+Measurement`，沿 CodeGraph 区分真实运行消费者和 Host 研究/导出测试。原生导入/骨骼与蒙皮捕获属于真实 SDK adapter；P2 数值求解器是共享算法，不拥有 RealityKit Entity。
将仅由 Native Host Tests、研究生成和触点导出消费的计算编排、checkpoint、试验报告、性能计时与测量移至明确的研究源码/测试归属（优先 `Tools/Performer/NativeResearch/` 由现有 Host 测试目标编译；复用现有 testable 入口，不再建立无实际消费者的 App 或运行时）。在生产链确有需要的绑定、姿态发布、真实蒙皮导入校验继续归共享原生资产/动作适配，不整文件机械搬进测试。正式运行可消费完整经过验证的动作，但 Release 编译源与依赖中不得带入研究生成及探针；Debug 保留现有真实研究动作选择和读取。
将 `Shared/Recital/Motion/` 中既有动作合同、采样、校验、`RecitalPerformerPose` 的姿态应用与仅研究的导出测量分界；同一个可信动作/原生绑定接口，不重写插值、归档格式、骨架或物理算法。
R1 T22 的 paused-candidate 与原始 Red/冻结源码不修改；同步新路径、调用方、测试 target 与启动脚本的迁移说明，保留原回执。不得先应用候选以证明重构，亦不启动新一轮研究。

验收：原生 HandRig、ContactSurface、SkinSurface、NativeImportContract、MotionBinding、TouchExport、NativeMotionGeneration 等现有适用验证正常在新归属中执行；相同冻结样本的绑定、原生骨态、源材料、几何/数值与失败语义等价。仅必要的重构回归使用已有样本，不启动 T22 新探索。实际 Release 源成员/链接及资产包检查无研究生成和未授权产物；Debug 仍可合法选择和播放现有实验动作；不将原生静态通过冒充动态质量通过。

<a id="p3-t3"></a>
### P3-T3 · 收敛双端欣赏会话与平台宿主边界

沿 `Shared/Recital/RecitalArchive.swift`、`RecitalSession.swift`、`RecitalAudioPlayer.swift`、`RecitalSpatialRuntime.swift`、`RecitalPlaybackViews.swift`、`MacRecitalView`、`RecitalWindowView` 与 `LiveAppGraph` 的实际流向。把共同归档、已准备演奏/谱面、动作读取、播放状态与采样时钟、ECS 呈现分别交给现有明确 owner，移除 P2 后已无用途的 Practice 依赖与跨层 helper。共享会话不持有 AVP 曲库导航、校准、空间窗口专有策略；`RecitalSession+Library` 的宿主装配与 Mac 窗口/相机各留在自身宿主。保留一座共享舞台和每次演出的唯一时钟，实际音频所有权 P4 实施。
核对 Xcode 同步组、sources membership、各 target 的 package product 依赖、installer 及测试入口；两个宿主平等消费共享源码，不再手动跨宿主挑选文件。确需跨端复用的呈现层可共用原生 API 或窄平台差异，ARKit/ImmersiveSpace、Volume Ornament、Mac 相机等明确平台能力不强行泛化。

验收：macOS 与 visionOS 27.2 的原有欣赏行为不变，实际选择曲目、静态预览、实验动作、光柱/触点开关、声音、暂停、定位、重播、曲终、切曲、关闭及恢复；曲库无匹配归档时仍明确静态预览，旧异步任务不能复活舞台；同一模型、时钟、纹理和资源正常交接/释放。两个 App 的 Debug/Release 构建与现有 Host/原生交互通过，不要求 R1 新整曲动作或新谱架分页。更新实际架构页与依赖检查。

## 阶段验收

按 P1 冻结配置和当前真实可用输入验证两个 App、练习共用琴、研究与正式编译边界、安装与归档身份、合法 Debug/Release 内容、实际原生画面与资源生命周期。跑现有 installers 正反例和 dependency checker，验证 Mac 不依赖 AVP、研究测试不泄漏到正式宿主。所有适用异常、错配、取消、重复进出、视角/显示设置与设备差异记录；只有实际测试证明的范围核销，R1 未通过的专业动作质量保留原状态。阶段审计 Go 后进入 P4。
