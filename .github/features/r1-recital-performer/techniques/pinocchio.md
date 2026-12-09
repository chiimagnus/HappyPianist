# Pinocchio · 刚体运动学与解析导数

所属：[T13](../plan-p1.md#p1-t13) · [技术研究](README.md)

**研究结论（截至 2026-12-09）：** 已运行同源刚体 FK/Jacobian 对照；未做皮肤或完整动作。

## 技术原理

树形递推组合局部刚体变换；解析 Jacobian 避免逐自由度差分。学习 SE(3)、坐标变换、关节顺序和空间速度。

- [官方项目](https://github.com/stack-of-tasks/pinocchio)

## 复现与实际结果

### 版本、输入及实验条件

Pinocchio 4.1.0 ARM64 wheel；冻结 q66 原 61 骨、68 轴、四态（q66、接受锚、失败试探终点、关节域中点）。按父子树及原旋转次序组合刚体。

### 实际结果、反例与限制

每态核对 12,444 个位置 Jacobian 标量，最大差 2.0061e-10 m/rad；FK 最大差 3.4022e-16 m；省原 scale 的真实骨点差约 .156 µm。0.238–1.112 ms 为刚体 FK+Jacobian 对照，不包含蒙皮/CMC。

### 复现入口与原件

[第一轮几何实验证据包](../research/2026-12-07/native-performance/geometry-external-candidates-20261209-evidence.zip) 中 `geometry_control.py`、`geometry-control-result.json` 的 pinocchio_rigid 项及 `source-review.json`。冻结模型按记录 SHA 恢复，按其原命令运行。

原始回执记录当时版本与条件。本次迁移整理没有重新运行该实验；对于未执行的候选，以下为待验证方案，不是已完成结果。

## 下一步复现与采用判据

固定指尖局部触点和自由腕，独立核对实际输入的坐标、Jacobian 与 Swift 结果；再衡量真实材料导数、复用价值和完整成本。

共同条件见 [T16](../plan-p1.md#p1-t16)，正式需求见 [idea.md](../idea.md)；任务状态由 [Todo](../todo.toml) 维护。后续本技术的原理、复现、失败和采用判断直接更新本页，不另起平行报告。
