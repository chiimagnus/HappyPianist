# SPIDER · 物理动作重定向与 MPC

所属：[T13](../plan-p1.md#p1-t13) · [技术研究](README.md)

**研究结论（截至 2026-12-09）：** 已核源码和独立 CPU batch 前提；未执行作者 MPC。

## 技术原理

采样式模型预测控制（MPC）在有限时间窗试探多种控制序列，按跟踪与接触代价选择动作，再滚动重规划。学习 reference tracking 和 residual control。

- [官方项目](https://github.com/facebookresearch/spider)

## 复现与实际结果

### 版本、输入及实验条件

作者 commit `1d607af226dcb5aeb8c1013335732ab513fff125`。核对 examples/run_cpu.py、spider/simulators/cpu.py、CPU 配置与 LICENSE；作者代码 CC BY-NC 4.0，项目拟用范围未明确。

### 实际结果、反例与限制

已实测的 32 世界 CPU batch 属于独立 [MuJoCo](mujoco.md) 合成控制，不是 SPIDER 策略或人体重定向。完整作者 MPC 未运行，不能报告成败或速度。

### 复现入口与原件

[第一轮几何实验证据包](../research/2026-12-07/native-performance/geometry-external-candidates-20261209-evidence.zip) 的 source-review.json 保存原文件 SHA 和独立实验命令；原作者源码不复制入正式仓库。完整 MPC 需先明确许可与实际合法输入。

原始回执记录当时版本与条件。本次迁移整理没有重新运行该实验；对于未执行的候选，以下为待验证方案，不是已完成结果。

## 下一步复现与采用判据

独立验证滚动时间窗、保持接触和重规划原理；许可明确后才运行原策略并对照固定同谱输入。

共同条件见 [T16](../plan-p1.md#p1-t16)，正式需求见 [idea.md](../idea.md)；任务状态由 [Todo](../todo.toml) 维护。后续本技术的原理、复现、失败和采用判断直接更新本页，不另起平行报告。
