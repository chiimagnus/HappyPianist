# 架构

HappyPianist 的正式运行时是原生 visionOS App；共享 Swift 包承载曲谱、演奏、练习和曲库逻辑。
浏览器空间原型用于设计走查，可选 Python 服务用于音乐生成和陪伴决策。
三者不是三个正式产品入口。

## 模块与所有权

| 范围 | 职责与入口 |
| --- | --- |
| AVP host | `HappyPianistAVPApp` 定义 Scene，`LiveAppGraph` 装配真实依赖；`AppState` 持有全局空间与校准状态。 |
| 曲库 | `SongLibraryViewModel` 编排选择、导入、试听和历史；文件事务、索引和进度由共享包维护。 |
| R1 欣赏 | `LiveAppGraph` 唯一持有 `RecitalSession`；`RecitalArchiveLoader` 校验同源归档，`RecitalAudioPlayer` actor 拥有音频文件、播放图及样本时钟。`RecitalWindowView` 呈现选曲、乐谱与控制，独立 `RecitalSpaceView` 拥有当次 RealityKit 资源。 |
| 准备与会话 | `PracticeLaunchViewModel` 管启动、曲谱准备和返回；`ARGuideViewModel` 协调设备、校准与会话。 |
| 练习核心 | `PracticeRoundSessionController` 拥有范围、配置、尝试、评估、指导与小节事实；`PracticeSessionRecorder` 管访问会话的 checkpoint 和最终保存。 |
| 平台输入输出 | AVP adapter 负责 ARKit、接触识别、麦克风和本地音频；共享 MIDI 模块提供 CoreMIDI 事件及输出。 |
| 空间呈现 | `ImmersiveView` 装配琴键、高亮、手部和人物 renderer；它们读取运行期事实，不拥有曲谱、练习进度或评分。 |

共享包 `Packages/HappyPianistCore` 的依赖以 `Package.swift` 为准：
`MusicXML`、`MIDI`、`Diagnostics` 提供底层能力，
`Practice` 组合演奏和练习逻辑，`Notation` 与 `Library` 消费相应领域模型。
共享包不能反向依赖 AVP host；View 可持有自身的呈现状态，
跨 Scene 或长生命周期业务状态必须有明确唯一 owner。

## 现有用户流程

正式 App 启动 Library 窗口，从曲库选曲或导入 MusicXML，选择钢琴模式并完成必要准备，
进入 Practice 窗口。校准和练习使用同一个 mixed ImmersiveSpace。
空间实体的显示由当前会话与 tracking 状态驱动；退出须关闭本次输入输出和空间资源，
并按[存储契约](storage.md)结束并保存会话。
`AppState` 为练习／校准与 R1 空间发放带代次的唯一所有权凭据。
入口在打开前保存自己的凭据，失败、取消、窗口消失及异步关闭只释放该凭据；
关闭完成前不允许新的所有者接管，旧窗口或旧回调不能关闭新空间。

曲库现有顶栏另提供「欣赏」，停止曲库试听后进入独立 Recital 窗口，不要求练习校准或启动 R2 会话。
换曲先关闭旧音频，再装入新归档；取消代次阻止过时结果写回。返回或窗口消失时取消观察、排空资源交接并关闭音频图，
进入非活动状态则暂停。每次窗口呈现另有身份，旧窗口的延迟退出不会清理重开的会话。

含空间资源的归档提供独立 mixed 欣赏空间。归档加载者先核对 App 独立固定的人物导入合同，
`RecitalSpatialRuntime` 再检查合同内已知部件、完整骨架与形态映射、静止矩阵和琴键机构，
同一份加载期绑定直接交给姿态消费者，不保存全局网格内容缓存。
原生 System 每帧至多发起一个音频样本位置请求；写回前核对曲目与资源代次。
琴键、制音器、踏板与人物读取同一个音频位置。人物直接消费完整 v4 帧的全部局部 TRS 与逐 primitive 形态权重，
按显式骨架路径和源／原生通道映射写入；加载时停止导入动画，不选择 USD 的任意首条动画，也不另建时钟。
同源房间、人物与钢琴共用空间根实体；独立灯光实体持有捕获的环境资源，各模型引用该灯光，避免对子级祖先形成循环引用。
每个异步加载阶段都检查取消、曲目身份与代次；失败或停止清理当次已加载引用。
观看位置只转换源房间的水平观察点与朝向，保留系统提供的真实眼高和头部姿态，不套用浏览器固定相机高度。
切曲先释放旧实体，加载完成后再接入新实体；退出取消在途请求、移除 System 组件并释放模型和形态引用。
已有实际 Float 层级与 GPU 几何对照，完整双手演出、材质／法线表现、建筑空间、长期资源预算和真机体验仍未验收。
当前没有默认验收曲目；隔离静态人物或 SDK 动画探针不能作为正式演出。

当前示范双手和 AI 虚拟演奏者是两套独立的呈现：
前者按曲谱指法与接触计划渲染，后者按 AI 演奏 schedule 渲染角色和另一架琴。
不能把它们描述成已经统一的完整演奏者。
[浏览器演奏空间原型](../website/prototype/README.md)独立于原生曲库与练习流程，目前用于 R1 欣赏资产、动作和空间验证。
本地开发页面直接回放 Git 中唯一当前人物及正式求解器的同版实际全身姿态；未完成时仅显示已有研究范围，正式播放和原生迁移仍遵循同版资产合同。
未来产品形态与阶段见 [Roadmap](roadmap.md)。

## 跨模块契约

- 曲谱解释、演奏时钟、输入观察与渲染之间的数据方向见[数据流](data-flow.md)。
- 持久化、导入事务、恢复及隐私见[存储](storage.md)。
- 音乐生成和陪伴决策的后端契约及播放状态见[AI 陪伴](ai-companion-requirements.md)；
  新增研发优先级见 Roadmap。
- SDK、原生资源、工具链和权限见[配置](configuration.md)，验证见[测试](testing.md)。

具体文件、调用者和实现以 CodeGraph、源码及有效构建配置为准。
