# 产品路线图

HappyPianist 面向 Apple Vision Pro，目标是让虚拟演奏者正确、自然、有表现力地演奏钢琴。

<a id="current-scope"></a>
## 当前工作范围

先把指法和踏板作为一次联合规划，在 Mac 上[整曲验收](testing.md#fingering-pedal-review)。
人物动作细节与整曲动作求解暂停；只有用户明确要求才恢复。

## 原生欣赏

从真实曲谱播放音乐、琴键与乐谱，并让同版人物演出自然、同步。
正式人物演出须通过[完整演出验收](testing.md#r1-quality)。现用 Rain；其他人物只供内部替换，不继承其验收。
[记谱引擎](architecture.md#曲谱与参考演奏)是独立能力，不随演出任务自动启动。

## 范围

旧练习、录制、评价、AI 陪伴已退役，[历史归档](https://github.com/chiimagnus/HappyPianist/tree/archive/practice-and-ai-2026-12-12)保留原实现。
不将旧功能视为交付前提。当前不做网络服务、房间布景、音游、聊天室、猜歌、无关音乐制作或旧空间书册设计。
