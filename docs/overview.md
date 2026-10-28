# 项目概览

HappyPianist 由 visionOS host、共享 Swift 核心、RealityKit 资产和可选电脑端 AI 服务组成：
Aria 负责音乐生成，Qwen3.5-0.8B 可负责实验型陪伴决策。源码位置、符号和调用关系以 CodeGraph 为准；
AVP host 负责 composition root 与 App Sandbox，核心包不反向依赖 host。

## 导航

| 问题 | 文档 |
| --- | --- |
| 依赖方向与不变量 | [architecture.md](architecture.md) |
| 曲谱、练习、输入、进度与 AI 的事实流 | [data-flow.md](data-flow.md) |
| 产品能力可作何种表述 | [piano-performance-quality.md](piano-performance-quality.md) |
| AI 陪伴需求与技术方向 | [ai-companion-requirements.md](ai-companion-requirements.md) |
| 工程设置、权限与可选服务 | [configuration.md](configuration.md) |
| 持久化与隐私边界 | [storage.md](storage.md) |
| 自动化、真机与人工证据 | [testing.md](testing.md) |

正式练习只从 MusicXML（`.musicxml`、`.xml`、`.mxl`）准备；
输入可来自麦克风、蓝牙 MIDI 或空间虚拟钢琴。虚拟钢琴既支持真实 fingertip contact，
也支持 visionOS 系统空间点击（gaze + pinch）直接发声；空间点击不伪造手别、指法或接触证据。
专业能力状态由[质量边界](piano-performance-quality.md)的证据门决定，
不能从实现或 Simulator 自动化单独推导。
