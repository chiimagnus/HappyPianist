# 产品路线图

HappyPianist 面向 Apple Vision Pro，目标是让虚拟演奏者正确、自然、有表现力地演奏钢琴。

当前优先推进[专业记谱引擎](../.github/features/piano-notation-engine/idea.md)；
[独立架构重构](../.github/features/architecture-refactoring/idea.md)已验收，R1 恢复后先开展多曲目算法重选与性能验证。

## R1 · 原生欣赏

| 优先级 | 交付结果 |
| --- | --- |
| P0 | 固定 Rain 与钢琴，重新选型；多曲目短段与整曲验证，萨蒂作为首个产品曲目 |
| P1 | 同一人物和算法在多种技法、难度和速度曲目完成整曲，以独立留出曲验证泛化 |
| P2 | 改善人物动作、表现力、材质、照明、音色及空间观感 |
| P3 | 完善选曲、看谱、播放、空间交互、恢复及性能 |

正式演奏先验收 Rain。其他人物可按规范导入并使用同一运行时求解，不继承 Rain 的动作或质量验收；
手部接触、整曲和真机仍逐角色核验，数据与舞台契约见[角色与演奏能力分离](architecture.md#角色与演奏能力分离)。
原生产品开发贯穿各阶段；曲谱来源增强不阻塞已有曲目，不建设网络服务或房间布景。

当前在 Mac App 验收同版人物、钢琴、曲谱、动作及声音的完整演出，并检查[适用质量门](testing.md#r1-quality)；
不安排 Vision Pro 真机或 Simulator，不把 Mac 结果当作空间专属能力的验收。
需求、方案及实时任务分别见 [R1 Feature](../.github/features/r1-recital-performer/idea.md) 及其计划、Todo。

## 范围

旧练习、录制、评价、AI 陪伴已退役，[历史归档](https://github.com/chiimagnus/HappyPianist/tree/archive/practice-and-ai-2026-12-12)保留原实现。
R2/R3 待演奏能力成熟后重新决定，不将旧功能视为交付前提。当前不做音游、聊天室、猜歌、无关音乐制作或旧空间书册设计。
