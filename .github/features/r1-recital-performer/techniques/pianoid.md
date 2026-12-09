# Pianoid · MIDI 驱动身体动作

所属：[T14](../plan-p1.md#p1-t14) · [技术研究](README.md)

**研究结论（截至 2026-12-09）：** 已核查发布入口、数据与身体动作边界；未运行模型。

## 技术原理

时序模型生成腕、肘、躯干和下肢关节运动。学习 MIDI 表征、身体骨架、扩散生成、重定向和时间对齐。

- [官方项目](https://github.com/joonhyungbae/pianoid)

## 复现与实际结果

### 版本、输入及实验条件

[v1.0.0](https://github.com/joonhyungbae/pianoid/releases/tag/v1.0.0) 检查点 197,475,603 B，MIT 代码不自动覆盖权重或 vendor。MOSA [Zenodo 11393449](https://zenodo.org/records/11393449) 标 CC BY4、文件访问受限。26 关节含腕、肘、躯干、下肢，不含逐指；不能假定足部响应 CC64。

### 实际结果、反例与限制

作者报告整套基准预处理约 15 分钟、GPU 推理约 10–20 分钟，非本机测试；未下载检查点或公开人物 body 二进制。当前无身体推理结果。

### 复现入口与原件

[12 月 5–6 日资源与许可调查](../research/2026-12-06/resource-research.md) 及 [解析脚本及无源帧证据包](../research/2026-12-07/native-performance/elise-scales-public-stream-20261209-evidence.zip) 内 elise-scales-reproduce.md 的发布/输入身份记录。尚无本机复现命令。

原始回执记录当时版本与条件。本次迁移整理没有重新运行该实验；对于未执行的候选，以下为待验证方案，不是已完成结果。

## 下一步复现与采用判据

合法取得模型后跑作者最小 MIDI 例，独立测身体轨迹帧数、手腕与原音乐对齐；作为双手之后的身体轨道，不能替换逐指动作或踏板事实。

共同条件见 [T16](../plan-p1.md#p1-t16)，正式需求见 [idea.md](../idea.md)；任务状态由 [Todo](../todo.toml) 维护。后续本技术的原理、复现、失败和采用判断直接更新本页，不另起平行报告。
