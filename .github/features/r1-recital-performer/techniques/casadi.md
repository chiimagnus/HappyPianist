# CasADi · 自动微分与非线性优化建模

所属：[T13](../plan-p1.md#p1-t13) · [技术研究](README.md)

**研究结论（截至 2026-12-09）：** 已复现局部约束和合成整窗；实际人体非线性整曲未验证。

## 技术原理

构造符号计算图和稀疏导数，把 q(t) 离散为多个时刻，增加位置、关节域、速度与时间约束。CasADi 是建模工具，不是 IPOPT 本身。

- [官方项目](https://github.com/casadi/casadi)

## 复现与实际结果

### 版本、输入及实验条件

Mac ARM64、Python 3.12.12、CasADi 3.7.2、NumPy 2.5.5。用原 G2 失败中点 18 对原面及原 q66 模型；先复现 163 几何行，再补 4 条关节域行；CasADi 构图并提供导数，IPOPT 求解。

### 实际结果、反例与限制

完整 167 行给出 q29/q31 +2.739560723／+1.105992112 mrad，最大差 5.17e-13 mrad；求解约 15.65 ms，不含准备。省掉 F2 仍收敛却违反该清距 33.6454 µm。另六时刻合成窗：逐步贪心失败，全窗仅节点穿过圆障碍；加入中点后独立线段距离达到 .6，属于合成夹具，不是通用 CCD。

### 复现入口与原件

从 [CasADi 初次对照证据包](../research/2026-12-07/native-performance/casadi-frozen-geometry-20261209-evidence.zip)、[第一轮几何实验证据包](../research/2026-12-07/native-performance/geometry-external-candidates-20261209-evidence.zip) 恢复 `casadi_control.py`、`geometry_control.py`、`source-review.json`、`python-freeze.txt`；按 source-review 的模型成员和 SHA 恢复原输入，使用其记录的隔离环境命令运行。结果分别在 casadi-control-result.json 与 geometry-control-result.json。

原始回执记录当时版本与条件。本次迁移整理没有重新运行该实验；对于未执行的候选，以下为待验证方案，不是已完成结果。

## 下一步复现与采用判据

将多时刻骨点目标、关节域、速度、真实键帽、保持及释放联合建模；与同谱 [mink](mink.md)、[TrajOpt](trajopt.md) 对照，用独立后验检验。

共同条件见 [T16](../plan-p1.md#p1-t16)，正式需求见 [idea.md](../idea.md)；任务状态由 [Todo](../todo.toml) 维护。后续本技术的原理、复现、失败和采用判断直接更新本页，不另起平行报告。
