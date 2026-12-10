# P0｜公开 SPM 独立性补充审查

日期：2026-12-10。依据提交 `4f5c8ca9` 及当时工作区的 manifest、公开类型和 CodeGraph 调用链。
本文件记录原 P0 验收之后确认的新架构要求；不替代原 `audit-p0.md` 的阶段结论，不代表整改已经实施。

## 决策

MusicXML、MIDIFile 与 MusicCore 面向未来各自独立公开发布。格式包只负责各自文件格式的忠实表达和读写，通用音乐模型不依赖具体格式；格式与通用音乐模型之间的转换由上层负责。

- MusicXML：拥有 MusicXML/MXL 文档模型、元素和属性、源身份、格式校验、解析及写入。支持范围以规范与公开 API 为准，不因 HappyPianist 的钢琴业务而限制其他合法乐器结构。可依赖必要的通用压缩库，不依赖 MusicCore、MIDIFile、PianoNotation 或产品。
- MIDIFile：拥有 SMF 的轨道、通道、时基、事件与编解码；不依赖 MusicCore、MusicXML 或实时 MIDI 设备。
- MusicCore：拥有与格式无关的音高、节奏、谱表、声部、小节、音乐记号、时间及身份等语义，以及确有共享价值的音乐规则。不承担 XML/SMF 解析、文件格式专属规则或产品业务。
- PianoNotation：继续依赖 MusicCore，负责排版和绘制。HappyPianistCore 组合独立能力；优先复用已有适配入口，不预先新增 Adapter SPM。

目标编译依赖：MusicXML → ZIPFoundation；MIDIFile 与 MusicCore 各自无其他音乐 package 依赖；PianoNotation → MusicCore；上层适配/产品 → 按需使用的格式包及 MusicCore。独立发布不等于禁止合理第三方依赖。

## 发现：MusicXML 的公共 API 仍直接耦合 MusicCore

**状态：待整改。** 这是新确认的架构边界，与原 P0 允许 `MusicXML → MusicCore` 的契约不同；并非发现了循环依赖或已证实的运行时回归。

- `Packages/MusicXML/Package.swift` 直接引用 `../MusicCore`，正式及测试 target 均依赖其 product。当前源码中有 10 个文件 `import MusicCore`。
- `MusicXMLModels.swift` 的 `MusicXMLScore`、`MusicXMLNoteEvent` 直接使用 `ScoreWedgeEvent`、`ScoreTimeSignatureEvent`、`ScoreWrittenPitch`、`ScoreWrittenRhythm` 等 MusicCore 类型；parser state 直接使用 `ScoreTimebase`，`MusicXMLStructureExpander` 使用 `ScoreWedgePairing`。因此删除 manifest 声明并不能解除实际耦合。
- `MusicCore/ScorePerformanceNotation.swift` 的 `rawElementToken`、`attributes` 等字段，以及部分 `sourceToken` 解析，将格式信息与通用语义混合；需按规范、真实消费者及来源保留需求逐字段审查，不能把含有 token 的类型一律迁出。通用音高、节奏、记号等仍留在 MusicCore。
- `Packages/HappyPianistCore/Sources/Practice/ScoreNotationProjection.swift` 已同时导入 MusicXML 和 MusicCore，并构造 `ScoreNotationProjection`；它是现有上层适配入口的证据。适配逻辑尚未覆盖本次拟分离的全部格式边界。

影响：独立使用或演进 MusicXML 目前仍须接受 MusicCore 的公开类型和版本契约；后续继续补齐 MusicXML 语义可能将更多格式细节渗入 MusicCore。原架构减少了转换成本，新边界会增加必要的格式到语义映射，但两者应有不同的事实所有权，不维护两份可写的同义模型。

## 后续整改与核销条件

1. 盘点公开 API、格式字段、通用事实及真实调用者，确定各自所有权。MusicXML 保留原始格式语义及身份，避免通过固定通用时基、推断或归一化丢失原始精度及信息；只迁入真正属于格式的内容，不复制整个 MusicCore。
2. 在现有上层适配路径完成格式模型到通用模型的显式转换；按职责区分文档结构解释与产品演奏策略。确保书写、实际演奏、记谱显示与来源映射不因重构而改变。同步正式消费者并删除旧桥接、重复逻辑和失效 API。
3. 独立验收：MusicXML 可脱离 HappyPianist 仓库其他音乐包单独构建、测试和被最小外部 Swift 工程调用，公开签名不泄漏 MusicCore 类型；MusicCore、MIDIFile 独立性保持，包级和 target 级无循环及跨层耦合。覆盖 XML/MXL、不同时间基准、复杂谱面、反复跳转、源身份、异常输入及已有测试。复核实际解析、记谱、播放、练习、离线导出及必要视觉/演奏证据；已合法补齐的 P1 语义不得退化。
4. 实施前同步 `idea.md`、`plan-p0.md` 与 P1–P4 受影响任务的依赖契约，更新 [P1-T5](plan-p1.md#p1-t5) 自动化检查的允许边界，禁止迁移完成后重新引入 MusicXML → MusicCore；实施中避免与进行中的 P1 修改冲突。正式公开发布前另行核对平台、许可证、API 文档、规范覆盖和版本策略。

本次只保存决策与静态审查证据，未修改代码、manifest、Feature Plan、任务状态或原 P0 审计，也未运行新的构建/测试；尚不能声明新架构验收通过。整改任务及实施时序待单独确认。
