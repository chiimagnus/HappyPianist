# 产品路线图

HappyPianist 面向 Apple Vision Pro，目标是让虚拟演奏者正确、自然、有表现力地演奏钢琴。

<a id="current-scope"></a>
## 原生欣赏

从真实曲谱欣赏音乐、琴键与乐谱。演奏质量以[真实按键和原速有声整曲](testing.md#whole-motion-preview)为准。
当前要重构的是从曲谱到动作的整条求解链，先只用林秋双手验证，不扩展全身，也不把播放改成接触驱动。
[记谱引擎](architecture.md#曲谱与参考演奏)是独立能力，不随演出任务自动启动。

## 范围

旧练习、录制、评价、AI 陪伴已退役，[历史归档](https://github.com/chiimagnus/HappyPianist/tree/archive/practice-and-ai-2026-12-12)保留原实现。
演奏网页也已退役。离线研究工具不属于原生运行时，不是使用 App 的前置条件。
不将旧功能视为交付前提。当前不做网络服务、房间布景、音游、聊天室、猜歌、无关音乐制作或旧空间书册设计。
