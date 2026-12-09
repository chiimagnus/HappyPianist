# Automatic Piano Fingering (APF) · 学习型自动指法

所属：[T14](../plan-p1.md#p1-t14) · [技术研究](README.md)

**研究结论（截至 2026-12-09）：** 源码与训练数据调查完成；未运行原模型。

## 技术原理

从音符上下文预测指法；作者研究自回归 LSTM 和图模型。学习音符图、序列模型、束搜索和多参考指法评价。

- [官方项目](https://github.com/PRamoneda/Automatic-Piano-Fingering)

## 复现与实际结果

### 版本、输入及实验条件

MIT 代码，公开 ArLSTM/ArGNN 模型及 beam search；训练来源 PIG、ThumbSet 另有非营利学术限制，现成模型许可须单独确认。

### 实际结果、反例与限制

尚无本机原 APF 模型预测或同谱指法结果。不能把 Lumikey 的推理结果归给 APF。

### 复现入口与原件

[12 月 5–6 日资源与许可调查](../research/2026-12-06/resource-research.md)、[自训练数据与许可调查](../research/training-data.md) 记录作者入口、数据与模型权利；[12 月 9 日原始对照报告](../research/2026-12-07/native-performance/README.md#external-candidates-round2) 记录尚未执行。

原始回执记录当时版本与条件。本次迁移整理没有重新运行该实验；对于未执行的候选，以下为待验证方案，不是已完成结果。

## 下一步复现与采用判据

确认模型与输入权限后运行作者验证例，固定手别、音高、时间和 release 对照 Lumikey/现有规划；检查多参考指法、冲突与实际动作。不以标签差异代替准确率。

共同条件见 [T16](../plan-p1.md#p1-t16)，正式需求见 [idea.md](../idea.md)；任务状态由 [Todo](../todo.toml) 维护。后续本技术的原理、复现、失败和采用判断直接更新本页，不另起平行报告。
