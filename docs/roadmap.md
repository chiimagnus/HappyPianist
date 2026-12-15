# 产品路线图

HappyPianist 面向 Apple Vision Pro，目标是让虚拟演奏者正确、自然、有表现力地演奏钢琴。

当前优先推进[专业记谱引擎](../.github/features/piano-notation-engine/idea.md)；
[独立架构重构](../.github/features/architecture-refactoring/idea.md)已验收，R1 人物演奏研发待用户授权恢复。

## R1 · 原生欣赏

| 优先级 | 交付结果 |
| --- | --- |
| P0 | 固定 Rain 与钢琴，完成双手连续短段，再完成萨蒂整曲 |
| P1 | 同一人物和算法泛化至不同技法、难度和速度的曲目，以留出曲目验证 |
| P2 | 改善人物动作、表现力、材质、照明、音色及空间观感 |
| P3 | 完善选曲、看谱、播放、空间交互、恢复及性能 |

先完成真实演奏，再研究人物泛化。原生产品开发贯穿各阶段，曲谱来源增强不阻塞已有曲目；
不提前建设多角色、网络服务或房间布景。

交付须在真实 Vision Pro 上完成同版人物、钢琴、曲谱、动作及声音的完整演出，并达到[质量门](testing.md#r1-quality)。
需求、方案及实时任务分别见 [R1 Feature](../.github/features/r1-recital-performer/idea.md) 及其计划、Todo。

## 范围

旧练习、录制、评价、AI 陪伴已退役，[历史归档](https://github.com/chiimagnus/HappyPianist/tree/archive/practice-and-ai-2026-12-12)保留原实现。
R2/R3 待演奏能力成熟后重新决定，不将旧功能视为交付前提。当前不做音游、聊天室、猜歌、无关音乐制作或旧空间书册设计。
