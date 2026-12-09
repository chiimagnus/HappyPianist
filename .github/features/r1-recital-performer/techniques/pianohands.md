# PianoHands.jl · 钢琴左右手分配

所属：[T14](../plan-p1.md#p1-t14) · [技术研究](README.md)

**研究结论（截至 2026-12-09）：** 已核分手算法与权利；未运行 Julia 模型。

## 技术原理

分手先决定左／右，再决定指法；双向序列模型可以利用前后上下文，但不保证手型可达。学习音符特征与双向 GRU。

- [官方项目](https://github.com/JuliaMusic/PianoHands.jl)

## 复现与实际结果

### 版本、输入及实验条件

[PianoHands.jl](https://github.com/JuliaMusic/PianoHands.jl) GPL-3.0、基于 PIG 分手的双向 GRU/JLD2；当前记录中无 Julia 环境，数据及权重需独立授权。

### 实际结果、反例与限制

没有本机手别预测、训练或同谱评分；不能将基于原手别运行的 Lumikey 视为分手结果。

### 复现入口与原件

[12 月 5–6 日资源与许可调查](../research/2026-12-06/resource-research.md)、[12 月 9 日原始对照报告](../research/2026-12-07/native-performance/README.md#external-candidates-round2) 保留已核实现与运行缺口。

原始回执记录当时版本与条件。本次迁移整理没有重新运行该实验；对于未执行的候选，以下为待验证方案，不是已完成结果。

## 下一步复现与采用判据

先确认合法 JLD2 权重及独立 Julia 环境，运行作者例；在同一谱测声部交叉、同音多声部、左右交替及后续机械可行性，不自动采用 GPL 实现。

共同条件见 [T16](../plan-p1.md#p1-t16)，正式需求见 [idea.md](../idea.md)；任务状态由 [Todo](../todo.toml) 维护。后续本技术的原理、复现、失败和采用判断直接更新本页，不另起平行报告。
