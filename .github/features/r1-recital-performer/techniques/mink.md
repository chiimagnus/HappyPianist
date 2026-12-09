# mink · 微分逆运动学与 QP

所属：[T13](../plan-p1.md#p1-t13) · [技术研究](README.md)

**研究结论（截至 2026-12-09）：** 已运行原 CPU 测试和原骨架已知可达 IK；未证明实际键面连续运动。

## 技术原理

Jacobian 将关节速度映射到指尖速度；QP 在任务误差、正则项和约束之间选择局部增量。学习 FK、位置任务、关节限位及阻尼。

- [官方项目](https://github.com/kevinzakka/mink)

## 复现与实际结果

### 版本、输入及实验条件

MuJoCo 4.1.0、mink 1.4.0、DAQP；同源 61 骨／68 参数刚体投影五态；四组已知可达姿态，36 frame task，同时使用关节域。

### 实际结果、反例与限制

先前原 14 方法／15 DAQP 调用通过；本轮四组 IK 3–5 次迭代，最大位置误差 4.383e-8 m、角度 2.338e-7 rad、约 1.69–4.37 ms；无真实琴键、皮肤、速度或连续时序。输入本来可达不等于所有乐谱目标可达。

### 复现入口与原件

[第二轮原始证据包](../research/2026-12-07/native-performance/external-candidates-round2-20261209-evidence.zip) 中 `mink_same_rig.py`、`mink-same-rig-result.json` 和依赖版本。原命令（项目根目录）：`.build/r1-external-candidates-20261209/venv/bin/python .build/r1-external-candidates-20261209/round2/mink_same_rig.py`。归档 manifest 固定 q66 模型及原几何 SHA；恢复后使用独立输出位置。

原始回执记录当时版本与条件。本次迁移整理没有重新运行该实验；对于未执行的候选，以下为待验证方案，不是已完成结果。

## 下一步复现与采用判据

用固定局部指尖与有限键帽目标跑双手自由腕、和弦、持键换位及整曲；加入明显碰撞代理，和同输入 DLS/整窗方法独立比较。

共同条件见 [T16](../plan-p1.md#p1-t16)，正式需求见 [idea.md](../idea.md)；任务状态由 [Todo](../todo.toml) 维护。后续本技术的原理、复现、失败和采用判断直接更新本页，不另起平行报告。
