# 产品路线图

HappyPianist 面向 Apple Vision Pro，目标是让虚拟演奏者正确、自然、有表现力地演奏钢琴。

<a id="current-scope"></a>
## 原生欣赏

从真实曲谱播放音乐、琴键与乐谱，让同版人物演出自然、同步。
[指法与踏板](testing.md#fingering-pedal-review)联合规划；人物动作先看[原速有声整曲预览](testing.md#whole-motion-preview)，严格触键另行诊断。
可回放的预览不等于[完整人物演出](testing.md#r1-quality)通过验收。
默认是完整林秋模型；Mac 可[配置](configuration.md#mac-models)独立求解与验收的局部模型。
[记谱引擎](architecture.md#曲谱与参考演奏)是独立能力，不随演出任务自动启动。

## 范围

旧练习、录制、评价、AI 陪伴已退役，[历史归档](https://github.com/chiimagnus/HappyPianist/tree/archive/practice-and-ai-2026-12-12)保留原实现。
不将旧功能视为交付前提。当前不做网络服务、房间布景、音游、聊天室、猜歌、无关音乐制作或旧空间书册设计。
