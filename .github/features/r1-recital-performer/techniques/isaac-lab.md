# Isaac Lab · 机器人仿真与学习框架

所属：[T13](../plan-p1.md#p1-t13) · [技术研究](README.md)

**研究结论（截至 2026-12-09）：** 完成固定版本源码核查；未执行原仿真测试。

## 技术原理

仿真环境统一状态、动作、奖励和重置；微分 IK 利用局部 Jacobian 与零空间控制。学习 differential IK、关节控制和任务定义。

- [官方项目](https://github.com/isaac-sim/IsaacLab)

## 复现与实际结果

### 版本、输入及实验条件

固定 `87ea41645bf87a94b81d7d7e8f2952e872bfc11d`；原 Python 3.12、torch 2.11.0、warp-lang 1.20.0。微分 IK 支持伪逆/SVD/转置/DLS；原测试依赖 simulator、OVPhysX 和机器人。

### 实际结果、反例与限制

源码中的软零空间居中与 J^T wrench 控制不等于硬关节域或真实连续接触。原 CPU/GPU 原始完整环境未运行；没有可报告的原作者通过数或时间。

### 复现入口与原件

[固定版本源码核查原件](../research/2026-12-07/native-performance/nvidia-source-review-20261208-evidence.zip) 记录原文件与原 DIK 测试。[12 月 9 日原始对照报告](../research/2026-12-07/native-performance/README.md#external-candidates-round2) 保留未执行边界。实际可移植子算法尚无复现命令或结果。

原始回执记录当时版本与条件。本次迁移整理没有重新运行该实验；对于未执行的候选，以下为待验证方案，不是已完成结果。

## 下一步复现与采用判据

在独立环境以同一个 Jacobian、目标、关节限位对照 DLS/伪逆与当前实现；若抽取纯数学，标明不是原测试全闭包。完整仿真待平台可用。

共同条件见 [T16](../plan-p1.md#p1-t16)，正式需求见 [idea.md](../idea.md)；任务状态由 [Todo](../todo.toml) 维护。后续本技术的原理、复现、失败和采用判断直接更新本页，不另起平行报告。
