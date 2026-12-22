# 产品路线图

HappyPianist 面向 Apple Vision Pro，目标是让虚拟演奏者正确、自然、有表现力地演奏钢琴。

<a id="current-scope"></a>
## 原生欣赏

从真实曲谱播放音乐、琴键与乐谱；演奏模型应按对琴键，动作自然并与声音同步。
默认模型是完整林秋；当前动作改进只使用独立配置的林秋双手，不扩展全身求解。
验收同时看[实际按键与原速有声整曲](testing.md#whole-motion-preview)；可回放的研究预览不等于已经通过。
[记谱引擎](architecture.md#曲谱与参考演奏)是独立能力，不随演出任务自动启动。

## 范围

旧练习、录制、评价、AI 陪伴已退役，[历史归档](https://github.com/chiimagnus/HappyPianist/tree/archive/practice-and-ai-2026-12-12)保留原实现。
不将旧功能视为交付前提。当前不做网络服务、房间布景、音游、聊天室、猜歌、无关音乐制作或旧空间书册设计。
