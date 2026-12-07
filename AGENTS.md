# HappyPianist 开发规范

面向 Apple Vision Pro 的原生空间钢琴应用。本文件是仓库唯一的 AGENTS.md。
产品方向以 [Roadmap](docs/roadmap.md) 为准，实现事实以源码、有效构建配置与测试为准。

## 开发前

- 核对 Roadmap 与相关 Feature 的需求、非目标和验收；原型、旧计划及历史验证不代表当前交付。
- 使用 CodeGraph 定位真实职责、调用链和最终副作用；修改 Apple API 前使用 Apple Docs Skill 核对目标 SDK 的可用性与行为。
- 当前原生开发与验收仅面向 visionOS 27.2（Xcode 27.2、Swift 6）。
  **禁止为向后兼容测试下载、安装或启动 visionOS 26.x、27.0 等旧版 Simulator runtime；不安排旧系统兼容验收。**
  执行前确认实际设备与 OS 为当前基线；缺失时报告，不自动切换或安装其它版本。
  现有最低部署目标不是兼容性承诺；未经用户明确决定，不更改部署目标、扩展平台或引入通用 Web 宿主。
  基线与运行入口见[配置](docs/configuration.md)、[测试](docs/testing.md)。
  共享核心、浏览器设计原型和可选 Python 后端各自遵循实际工具链；原型不是原生运行时。
- Vision Pro Simulator 的交互式开发、调试和验收统一使用 Roamer CLI（命令 `roamer`）：
  App 操控、AX 检查、点击、手势、空间位姿调整、截图和音画录制均通过 Roamer，
  禁止使用 Peekaboo CLI、Computer Use CLI 或其他宿主桌面自动化工具操作模拟器窗口或 Device Hub。
  Roamer 能力缺失或失败时先诊断并修复，不得绕回宿主桌面操控。构建、安装及自动化测试仍使用原生 Xcode 工具链，
  不影响浏览器原型的独立验收。截图、AX 与实际测试足够时不录屏；
  仅为时间连续性、音画同步及完整演出验收录制必要区间，详见[证据选择](docs/testing.md#证据选择与录像)。
- R1 网页直接回放最新正式求解器已产出的同版人物、骨架、钢琴、音乐输入与完整姿态；
  按[原型运行说明](website/prototype/README.md)发布并提交 Git，禁止另行求解临时全曲、补造未计算区间或保留旧网页动作。
  未验收结果只显示真实研究范围和失败指标，不进入正式演出或原生迁移；独立研究使用冻结输入。

## 架构与工程

- 原生优先：Swift、SwiftUI、RealityKit、ARKit、CoreMIDI、AVFoundation。
  新增依赖或自研机制须有实际能力缺口或测量依据。
- 按真实职责划分呈现、领域规则、状态与副作用；不强制 MVVM、协议或工厂。
  共享核心不得依赖 AVP host；可写业务状态、演奏时钟及长生命周期资源各有唯一所有者。
  复用现有装配点按需注入依赖，不默认新增单例；新实现同一任务接入真实消费者。
- UI 与原生对象遵循实际 actor 隔离；`async` 与 `Task` 不等于后台执行，解析、阻塞 I/O 和重计算须离开主 Actor。
  跨隔离边界传递必要的 Sendable 数据，不以 `nonisolated(unsafe)`、`@unchecked Sendable` 或延迟派发掩盖竞态。
  异步写回核对身份与代次；结束或切换时取消自身任务、停止输出并释放所属资源。
- 新 SwiftUI 状态优先 Observation，保持稳定身份、焦点、输入及辅助功能。
  普通交互优先系统语义控件；仅在必要时采用 UIKit 或自定义呈现。
  不以强制刷新、重复布局、固定等待或无界缓存掩盖性能问题；优化须有实测依据。
- 替代完成时，同一任务清理已无消费者的旧 API、状态、测试及双轨分支。
  不预建兼容层、备用实现或第二套业务持久化；明确保留的产品入口不属于废弃代码。

## 音乐与数据边界

- 当前正式练习只接受 MusicXML（含 MXL）。从曲谱生成唯一 `ScorePerformancePlan`，
  `PreparedPractice` 必须具备可演奏 steps 和小节结构；新增来源前先定义产品语义与数据契约。
  不伪造小节、指法或谱面事实，不新增无小节的备用练习路径。
- 记谱、声音、琴键和示范动作消费同一演奏事实与实际播放时序。
  AI 创意输出不作为评分真值；系统与 AI 播放、派生渲染及 Simulator 合成数据不得成为用户演奏证据。
  未观察、低置信度及证据不足不等于错误；每次指导最多选择一个有范围和完成条件的可复测动作。
- 学习事实以源小节为持久化单位；练习配置、恢复位置、曲谱元数据及会话记录各按存储契约保存。
  派生表现、逐音评价或运行期指导证据不写入练习进度。
  导入、保存及恢复遵循曲谱身份、版本和事务边界；失败显式反馈、保留可恢复数据，
  不覆盖其他数据职责或把损坏存档当作空库。
- 业务诊断统一使用 `DiagnosticsReporting`，导出须脱敏；不持久化或导出原始感知数据、凭据及不必要的私有信息。
  用户明确录制或导入的业务数据按[存储契约](docs/storage.md)处理；设置复用已有 key、默认值及其所有者。
- 音乐生成与陪伴决策分别遵从用户所选后端；失败不自动切换。
  AI 让位及播放时序遵循 [AI 陪伴契约](docs/ai-companion-requirements.md)。

## visionOS 空间与交互

以下规则适用于原生空间功能，不要求共享纯逻辑包或浏览器原型采用相同框架。

- 按用户任务选择 Window、Volume 或 ImmersiveSpace，使用稳定 Scene ID。
  当前校准和练习共用一个 mixed ImmersiveSpace；不靠额外窗口或重复会话修补导航。
  `pushWindow` 只用于单层前进与返回，不在 pushed window 再次 push。
- 普通控制优先系统 toolbar、ornament、glass 和 hover；独立 Window 的初始位置不等于持续贴附。
  3D 交互使用 entity-targeted gesture 及必要的 collision／input component。
  不依赖固定屏幕或原始 gaze 坐标；按实际空间转换 points、metres 与实体坐标。
- 使用 RealityView 与原生 Entity／Component／System，不自建平行场景图或渲染循环。
  `RealityView.update` 同步已有状态；资源按实际生命周期初始化或异步加载，
  不随高频更新重复创建网格、加载资产或执行重计算。连续运动按实际帧时间和音乐时钟推进，
  不能用 SwiftUI 状态重算次数作为动画时钟。
  生成资产修改生成源并重新生成约定产物，不手工修补生成网格。
- 真实钢琴模式保持现实乐器可见；接触、琴键、谱面和人物共享相应键盘坐标契约。
  示范动作按真实 transport、琴键几何及音符身份呈现；只抑制实际成功呈现的音符引导，失败保留对应键面贴片。
  荧光手套、示范手及虚拟演奏者只负责呈现，不反向写入用户观察、判定或进度。
- 仅在沉浸空间按当前场景需要启动 ARKit provider，依据 SDK 请求所需权限并核对能力。
  本项目停止后重启创建新的 session/providers；异步任务只操作自身捕获的 runtime。
  用 anchor UUID 关联实体，存档校准不等于实时定位就绪。
  授权拒绝、追踪丢失或不支持时提供恢复路径；真实手部缺失或不完整时隐藏相应渲染。
  场景 reset、挂起或退出时清理所属实体、任务及监听，拒绝迟到结果恢复旧场景。

## 按改动阅读

| 改动范围 | 必读 |
| --- | --- |
| 产品需求与优先级 | [Roadmap](docs/roadmap.md)、相关 `.github/features/` |
| 模块依赖、Scene 与会话所有权 | [架构](docs/architecture.md) |
| 曲谱、演奏、输入、指法与空间同步 | [数据流](docs/data-flow.md)、[质量边界](docs/piano-performance-quality.md) |
| 导入、保存、恢复及隐私 | [存储](docs/storage.md) |
| 原生资源、工具链、设备及权限 | [配置](docs/configuration.md) |
| AI 陪伴与后端 | [AI 陪伴](docs/ai-companion-requirements.md)、[后端运行](python_backend/README.md) |
| 实现与验收 | [测试](docs/testing.md) |

## 完成标准

- 从根因解决问题，尽可能覆盖受影响功能全部适用环境、设备、配置、输入、异常、时序、极端情况及可行组合。
  不只测代表性用例；验证最终副作用及恢复，逐项说明未测原因、影响、替代证据、补验及是否阻塞交付。
- 使用现有 Swift Testing、Xcode／Simulator／真机及适用的原型和后端测试入口。
  构建或模拟不能代替真实设备、音乐质量与教学效果的验收，详见[测试](docs/testing.md)。
- Roadmap 管产品阶段，Feature 的 idea、plan、todo 分别管理需求、方案和任务状态；
  历史 audit 不作为当前实现。改变长期契约时在同一任务更新其唯一文档所有者并核对导航、链接及 diff。
- Feature 研究与实验的长期证据归入对应 `.github/features/<slug>/research/`：每轮完成后保存研究结论、失败、
  来源和版本身份、复现步骤及必要实际结果。
  `.build/` 只保留活跃计算及可重建产物；清理前核对重要研究已归档，不复制依赖、完整构建缓存或未经授权的原始数据。
